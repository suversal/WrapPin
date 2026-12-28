use std::ffi::{CStr, CString, c_char, c_void};
use std::net::{IpAddr, Ipv6Addr, SocketAddr};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::ptr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use idevice::dvt::{
    location_simulation::LocationSimulationClient, remote_server::RemoteServerClient,
};
use idevice::remote_pairing::{
    PairableHost, PairableHostInfo, PeerDevice, RemotePairingClient, RpPairingFile,
    RpPairingSocket, connect_tls_psk_tunnel_native,
};
use idevice::rsd::RsdHandshake;
use idevice::{IdeviceError, RsdService, tcp};
use tokio::net::{TcpListener, TcpStream};
use tokio::time::{Instant, sleep, timeout};

const DEFAULT_HOST_NAME: &str = "WrapPin";
const DEFAULT_HOST_MODEL: &str = "Mac17,7";
const CANCELLED_ERROR: &str = "Pairing was cancelled.";
const LOCATION_CANCELLED_ERROR: &str = "The location session was stopped.";
const SESSION_TIMEOUT: Duration = Duration::from_secs(15);

pub type ReadyCallback = Option<
    extern "C" fn(
        context: *mut c_void,
        service_identifier: *const c_char,
        port: u16,
        txt_keys: *const *const c_char,
        txt_values: *const *const c_char,
        txt_count: usize,
    ),
>;

pub type ProgressCallback = Option<extern "C" fn(context: *mut c_void, stage: i32)>;

pub type PinCallback = Option<extern "C" fn(context: *mut c_void, pin: *const c_char)>;

#[repr(C)]
pub struct RemotePairingSession {
    cancelled: Arc<AtomicBool>,
}

#[repr(C)]
pub struct LocationSession {
    cancelled: Arc<AtomicBool>,
    coordinates: Arc<Mutex<LocationCoordinates>>,
}

#[derive(Clone, Copy, PartialEq)]
struct LocationCoordinates {
    latitude: f64,
    longitude: f64,
}

impl LocationCoordinates {
    fn validated(latitude: f64, longitude: f64) -> Result<Self, &'static str> {
        if latitude.is_finite()
            && longitude.is_finite()
            && (-90.0..=90.0).contains(&latitude)
            && (-180.0..=180.0).contains(&longitude)
        {
            Ok(Self {
                latitude,
                longitude,
            })
        } else {
            Err("That location is outside the valid coordinate range.")
        }
    }
}

#[repr(C)]
pub struct RemotePairingResult {
    pub error_message: *mut c_char,
    pub device_name: *mut c_char,
    pub device_model: *mut c_char,
    pub device_udid: *mut c_char,
    pub pairing_record: *mut u8,
    pub pairing_record_length: usize,
    pub host_alt_irk: *mut u8,
    pub host_alt_irk_length: usize,
}

#[repr(C)]
pub struct LocationResult {
    pub error_message: *mut c_char,
    pub error_stage: i32,
    pub error_is_recoverable: i32,
    pub error_detail: *mut c_char,
}

/// Where a location session failed. The numeric values are part of the C ABI:
/// Swift maps them to its own failure stages, so the wording of an error
/// message can change without affecting classification. Never renumber.
#[repr(i32)]
#[derive(Clone, Copy, Debug, PartialEq)]
enum LocationStage {
    Unknown = 0,
    PairingRecord = 1,
    Discovery = 2,
    VpnConnection = 3,
    PairVerification = 4,
    TunnelCreation = 5,
    TunnelConnection = 6,
    TunnelSecurity = 7,
    ServiceDirectory = 8,
    ServiceHandshake = 9,
    LocationService = 10,
    LocationInitialWrite = 11,
    LocationActiveWrite = 12,
    LocationEngine = 13,
    LocationRestore = 14,
    Cancelled = 15,
}

#[derive(Clone, Debug, PartialEq)]
struct LocationError {
    stage: LocationStage,
    /// The device tunnel was not reachable yet; the app may retry discovery.
    recoverable: bool,
    message: &'static str,
    /// The underlying error kind, for copied diagnostics only. See `FailureDetail`.
    detail: Option<String>,
}

impl LocationError {
    const fn new(stage: LocationStage, message: &'static str) -> Self {
        Self {
            stage,
            recoverable: false,
            message,
            detail: None,
        }
    }

    const fn recoverable(stage: LocationStage, message: &'static str) -> Self {
        Self {
            stage,
            recoverable: true,
            message,
            detail: None,
        }
    }

    const fn cancelled() -> Self {
        Self::new(LocationStage::Cancelled, LOCATION_CANCELLED_ERROR)
    }

    fn with_detail(mut self, error: &impl FailureDetail) -> Self {
        self.detail = error.failure_detail();
        self
    }
}

/// A short description of why an underlying step failed, shown only in the
/// copied diagnostics. It keeps error kinds and codes, never device-provided
/// text, so it cannot carry pairing material, device names or locations.
trait FailureDetail {
    fn failure_detail(&self) -> Option<String>;
}

impl FailureDetail for () {
    fn failure_detail(&self) -> Option<String> {
        None
    }
}

impl FailureDetail for std::io::Error {
    fn failure_detail(&self) -> Option<String> {
        Some(match self.raw_os_error() {
            Some(code) => format!("io {:?} (os {code})", self.kind()),
            None => format!("io {:?}", self.kind()),
        })
    }
}

impl FailureDetail for IdeviceError {
    fn failure_detail(&self) -> Option<String> {
        if let IdeviceError::Socket(error) = self {
            return error
                .failure_detail()
                .map(|detail| format!("idevice Socket {}: {detail}", self.code()));
        }
        // Only the variant name: its payload may hold device-provided text.
        let debug = format!("{self:?}");
        let variant: String = debug
            .chars()
            .take_while(|character| character.is_ascii_alphanumeric() || *character == '_')
            .collect();
        Some(format!("idevice {variant} {}", self.code()))
    }
}

pub type LocationStartedCallback = Option<extern "C" fn(context: *mut c_void)>;

impl RemotePairingResult {
    fn empty() -> Self {
        Self {
            error_message: ptr::null_mut(),
            device_name: ptr::null_mut(),
            device_model: ptr::null_mut(),
            device_udid: ptr::null_mut(),
            pairing_record: ptr::null_mut(),
            pairing_record_length: 0,
            host_alt_irk: ptr::null_mut(),
            host_alt_irk_length: 0,
        }
    }
}

struct CallbackSet {
    ready: ReadyCallback,
    pin: PinCallback,
    progress: ProgressCallback,
    context: *mut c_void,
}

unsafe impl Send for CallbackSet {}

struct CompletedPairing {
    device_name: String,
    device_model: String,
    device_udid: String,
    pairing_record: Vec<u8>,
    host_alt_irk: Vec<u8>,
}

#[unsafe(no_mangle)]
pub extern "C" fn wp_remote_pairing_session_create() -> *mut RemotePairingSession {
    Box::into_raw(Box::new(RemotePairingSession {
        cancelled: Arc::new(AtomicBool::new(false)),
    }))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn wp_remote_pairing_session_cancel(session: *mut RemotePairingSession) {
    if let Some(session) = unsafe { session.as_ref() } {
        session.cancelled.store(true, Ordering::Release);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn wp_remote_pairing_session_run(
    session: *mut RemotePairingSession,
    host_name: *const c_char,
    host_model: *const c_char,
    ready_callback: ReadyCallback,
    pin_callback: PinCallback,
    progress_callback: ProgressCallback,
    context: *mut c_void,
    result: *mut RemotePairingResult,
) -> i32 {
    if session.is_null() || result.is_null() {
        return 2;
    }

    unsafe { *result = RemotePairingResult::empty() };

    let session = unsafe { &*session };

    let host_name = unsafe { optional_c_string(host_name, DEFAULT_HOST_NAME) };
    let host_model = unsafe { optional_c_string(host_model, DEFAULT_HOST_MODEL) };
    let callbacks = CallbackSet {
        ready: ready_callback,
        pin: pin_callback,
        progress: progress_callback,
        context,
    };
    let cancellation = Arc::clone(&session.cancelled);

    let execution = catch_unwind(AssertUnwindSafe(|| {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
            .map_err(|_| "WrapPin could not start its pairing engine.".to_string())?;

        runtime.block_on(async {
            timeout(
                Duration::from_secs(120),
                run_pairing(host_name, host_model, callbacks, cancellation),
            )
            .await
            .map_err(|_| "Pairing took too long. Return to WrapPin and try again.".to_string())?
        })
    }));

    match execution {
        Ok(Ok(completed)) => {
            unsafe { write_success(&mut *result, completed) };
            0
        }
        Ok(Err(message)) => {
            unsafe { (*result).error_message = owned_c_string(message) };
            1
        }
        Err(_) => {
            unsafe {
                (*result).error_message =
                    owned_c_string("The pairing engine stopped unexpectedly.");
            }
            1
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn wp_remote_pairing_result_destroy(result: *mut RemotePairingResult) {
    let Some(result) = (unsafe { result.as_mut() }) else {
        return;
    };

    for value in [
        result.error_message,
        result.device_name,
        result.device_model,
        result.device_udid,
    ] {
        if !value.is_null() {
            unsafe { drop(CString::from_raw(value)) };
        }
    }

    unsafe {
        destroy_byte_buffer(result.pairing_record, result.pairing_record_length);
        destroy_byte_buffer(result.host_alt_irk, result.host_alt_irk_length);
    }
    *result = RemotePairingResult::empty();
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn wp_remote_pairing_session_destroy(session: *mut RemotePairingSession) {
    if !session.is_null() {
        unsafe { drop(Box::from_raw(session)) };
    }
}

/// Returns 1 when an mDNS remote-pairing announcement belongs to the device
/// represented by this pairing record, and 0 for a non-match or malformed data.
/// The full pair-verify handshake remains the final identity check.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wp_pairing_record_matches_service(
    pairing_record: *const u8,
    pairing_record_length: usize,
    service_identifier: *const c_char,
    auth_tag: *const c_char,
) -> i32 {
    if pairing_record.is_null()
        || pairing_record_length == 0
        || service_identifier.is_null()
        || auth_tag.is_null()
    {
        return 0;
    }

    let execution = catch_unwind(AssertUnwindSafe(|| {
        let pairing_record =
            unsafe { std::slice::from_raw_parts(pairing_record, pairing_record_length) };
        let Ok(pairing_file) = RpPairingFile::from_bytes(pairing_record) else {
            return false;
        };
        let Some(alt_irk) = pairing_file.alt_irk() else {
            return false;
        };
        let Ok(service_identifier) = (unsafe { CStr::from_ptr(service_identifier) }).to_str()
        else {
            return false;
        };
        let Ok(auth_tag) = (unsafe { CStr::from_ptr(auth_tag) }).to_str() else {
            return false;
        };

        PeerDevice::validate_auth_tag(alt_irk, service_identifier.trim(), auth_tag.trim())
    }));

    matches!(execution, Ok(true)) as i32
}

/// Run the same initial handshake as a real session, without credentials,
/// tunnel creation, or location writes. Called off the UI thread.
/// # Safety
/// `peer_address` must be a valid NUL-terminated C string or null.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wp_probe_pairing_service(
    peer_address: *const c_char,
    port: u16,
) -> i32 {
    let result = catch_unwind(|| {
        let host = unsafe { optional_c_string(peer_address, "") };
        let Ok(ip) = host.parse::<IpAddr>() else {
            return false;
        };
        let Ok(runtime) = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
        else {
            return false;
        };
        runtime.block_on(async {
            let cancelled = Arc::new(AtomicBool::new(false));
            let probe = open_pairing_channel(SocketAddr::new(ip, port), &cancelled);
            matches!(timeout(Duration::from_secs(3), probe).await, Ok(Ok(_)))
        })
    });
    matches!(result, Ok(true)) as i32
}

#[unsafe(no_mangle)]
pub extern "C" fn wp_location_session_create() -> *mut LocationSession {
    Box::into_raw(Box::new(LocationSession {
        cancelled: Arc::new(AtomicBool::new(false)),
        coordinates: Arc::new(Mutex::new(LocationCoordinates {
            latitude: 0.0,
            longitude: 0.0,
        })),
    }))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn wp_location_session_cancel(session: *mut LocationSession) {
    if let Some(session) = unsafe { session.as_ref() } {
        session.cancelled.store(true, Ordering::Release);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn wp_location_session_update(
    session: *mut LocationSession,
    latitude: f64,
    longitude: f64,
) -> i32 {
    let Some(session) = (unsafe { session.as_ref() }) else {
        return 2;
    };
    let Ok(coordinates) = LocationCoordinates::validated(latitude, longitude) else {
        return 1;
    };
    let Ok(mut current) = session.coordinates.lock() else {
        return 2;
    };
    *current = coordinates;
    0
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn wp_location_session_run(
    session: *mut LocationSession,
    pairing_record: *const u8,
    pairing_record_length: usize,
    peer_address: *const c_char,
    remote_pairing_port: u16,
    service_identifier: *const c_char,
    auth_tag: *const c_char,
    latitude: f64,
    longitude: f64,
    started_callback: LocationStartedCallback,
    context: *mut c_void,
    result: *mut LocationResult,
) -> i32 {
    if session.is_null()
        || result.is_null()
        || pairing_record.is_null()
        || pairing_record_length == 0
    {
        return 2;
    }

    unsafe {
        (*result).error_message = ptr::null_mut();
        (*result).error_stage = LocationStage::Unknown as i32;
        (*result).error_is_recoverable = 0;
        (*result).error_detail = ptr::null_mut();
    }

    let session = unsafe { &*session };
    let pairing_record =
        unsafe { std::slice::from_raw_parts(pairing_record, pairing_record_length).to_vec() };
    let peer_address = unsafe { optional_c_string(peer_address, "10.7.0.1") };
    let service_identifier = unsafe { optional_c_string(service_identifier, "") };
    let auth_tag = unsafe { optional_c_string(auth_tag, "") };
    let cancellation = Arc::clone(&session.cancelled);
    let coordinates = Arc::clone(&session.coordinates);
    if let Ok(mut current) = coordinates.lock() {
        *current = LocationCoordinates {
            latitude,
            longitude,
        };
    }
    let callback_context = context as usize;

    let execution = catch_unwind(AssertUnwindSafe(|| {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(3)
            .enable_all()
            .build()
            .map_err(|_| {
                LocationError::new(
                    LocationStage::LocationEngine,
                    "WrapPin could not start its device session.",
                )
            })?;

        runtime.block_on(run_location_session(
            pairing_record,
            peer_address,
            remote_pairing_port,
            service_identifier,
            auth_tag,
            coordinates,
            started_callback,
            callback_context,
            cancellation,
        ))
    }));

    match execution {
        Ok(Ok(())) => 0,
        Ok(Err(error)) => {
            unsafe { write_location_error(&mut *result, error) };
            1
        }
        Err(_) => {
            unsafe {
                write_location_error(
                    &mut *result,
                    LocationError::new(
                        LocationStage::LocationEngine,
                        "The location session stopped unexpectedly.",
                    ),
                );
            }
            1
        }
    }
}

unsafe fn write_location_error(result: &mut LocationResult, error: LocationError) {
    result.error_message = owned_c_string(error.message);
    result.error_stage = error.stage as i32;
    result.error_is_recoverable = error.recoverable as i32;
    result.error_detail = error.detail.map_or(ptr::null_mut(), owned_c_string);
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn wp_location_result_destroy(result: *mut LocationResult) {
    let Some(result) = (unsafe { result.as_mut() }) else {
        return;
    };
    if !result.error_message.is_null() {
        unsafe { drop(CString::from_raw(result.error_message)) };
    }
    if !result.error_detail.is_null() {
        unsafe { drop(CString::from_raw(result.error_detail)) };
    }
    result.error_message = ptr::null_mut();
    result.error_stage = LocationStage::Unknown as i32;
    result.error_is_recoverable = 0;
    result.error_detail = ptr::null_mut();
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn wp_location_session_destroy(session: *mut LocationSession) {
    if !session.is_null() {
        unsafe { drop(Box::from_raw(session)) };
    }
}

// A new setup must not advertise the old identifier with newly generated keys.
// Successful records keep this identity for subsequent location connections.
fn fresh_pairing_record(host_name: &str) -> RpPairingFile {
    let mut record = RpPairingFile::generate(host_name);
    record.identifier = uuid::Uuid::new_v4().to_string();
    record
}

fn pairing_listener() -> std::io::Result<TcpListener> {
    let socket = socket2::Socket::new(socket2::Domain::IPV6, socket2::Type::STREAM, None)?;
    socket.set_only_v6(false)?;
    socket.set_nonblocking(true)?;
    socket.bind(&SocketAddr::new(Ipv6Addr::UNSPECIFIED.into(), 0).into())?;
    socket.listen(8)?;
    TcpListener::from_std(socket.into())
}

fn report_pairing_progress(callbacks: &CallbackSet, stage: i32) {
    if let Some(callback) = callbacks.progress {
        callback(callbacks.context, stage);
    }
}

async fn run_pairing(
    host_name: String,
    host_model: String,
    callbacks: CallbackSet,
    cancellation: Arc<AtomicBool>,
) -> Result<CompletedPairing, String> {
    if cancellation.load(Ordering::Acquire) {
        return Err(CANCELLED_ERROR.to_string());
    }

    let listener = pairing_listener()
        .map_err(|_| "WrapPin could not open a local pairing connection.".to_string())?;
    let port = listener
        .local_addr()
        .map_err(|_| "WrapPin could not determine its pairing port.".to_string())?
        .port();

    let mut pairing_record = fresh_pairing_record(&host_name);
    let host_info = PairableHostInfo::generate(&host_name, &host_model);
    let host_alt_irk = host_info.alt_irk.to_vec();
    let service_identifier = pairing_record.identifier.clone();

    report_pairing_progress(&callbacks, 1); // dual-stack listener ready
    publish_ready_callback(&callbacks, &service_identifier, port, &host_info);

    let (stream, peer_address) = tokio::select! {
        accepted = listener.accept() => {
            accepted.map_err(|_| "The iPhone could not connect to WrapPin.".to_string())?
        }
        _ = wait_for_cancellation(Arc::clone(&cancellation)) => {
            return Err(CANCELLED_ERROR.to_string());
        }
    };

    let is_ipv4 = peer_address.is_ipv4()
        || matches!(peer_address.ip(), IpAddr::V6(address) if address.to_ipv4_mapped().is_some());
    report_pairing_progress(&callbacks, if is_ipv4 { 2 } else { 3 });
    report_pairing_progress(&callbacks, 4); // waiting for handshake and pair-setup M1
    let pin_callback = callbacks.pin;
    let callback_context = callbacks.context as usize;
    let socket = RpPairingSocket::new_device(stream);
    let mut pairable_host = PairableHost::new(socket, host_info);

    let peer = tokio::select! {
        outcome = pairable_host.accept(&mut pairing_record, move |pin| async move {
            if let Some(callback) = pin_callback
                && let Ok(pin) = CString::new(pin)
            {
                callback(callback_context as *mut c_void, pin.as_ptr());
            }
        }) => {
            outcome.map_err(|error| {
                // Only fixed stage codes cross the diagnostic boundary, never peer text.
                let message = error.to_string();
                let stage = if message.contains("device requested pair-verify") { 5 } else { 6 };
                report_pairing_progress(&callbacks, stage);
                friendly_pairing_error(&message)
            })?
        }
        _ = wait_for_cancellation(Arc::clone(&cancellation)) => {
            return Err(CANCELLED_ERROR.to_string());
        }
    };

    Ok(CompletedPairing {
        device_name: peer.name,
        device_model: peer.model,
        device_udid: peer.remotepairing_udid,
        pairing_record: pairing_record.to_bytes(),
        host_alt_irk,
    })
}

#[allow(clippy::too_many_arguments)]
async fn run_location_session(
    pairing_record_bytes: Vec<u8>,
    peer_address: String,
    remote_pairing_port: u16,
    service_identifier: String,
    auth_tag: String,
    coordinates: Arc<Mutex<LocationCoordinates>>,
    started_callback: LocationStartedCallback,
    callback_context: usize,
    cancellation: Arc<AtomicBool>,
) -> Result<(), LocationError> {
    use LocationStage as Stage;

    let mut applied_coordinates = current_coordinates(&coordinates)?;
    if remote_pairing_port == 0 || service_identifier.is_empty() || auth_tag.is_empty() {
        return Err(LocationError::new(
            Stage::Discovery,
            "WrapPin could not identify this iPhone's pairing service.",
        ));
    }

    let mut pairing_file = RpPairingFile::from_bytes(&pairing_record_bytes).map_err(|_| {
        LocationError::new(
            Stage::PairingRecord,
            "The saved pairing record could not be read.",
        )
    })?;
    let alt_irk = pairing_file.alt_irk().ok_or(LocationError::new(
        Stage::PairingRecord,
        "The saved pairing record is missing its device identity.",
    ))?;
    if !PeerDevice::validate_auth_tag(alt_irk, &service_identifier, &auth_tag) {
        return Err(LocationError::new(
            Stage::PairingRecord,
            "The discovered device did not match the paired iPhone.",
        ));
    }
    check_location_cancellation(&cancellation)?;

    let peer_ip: IpAddr = peer_address.parse().map_err(|_| {
        LocationError::new(
            Stage::VpnConnection,
            "The device tunnel returned an invalid device address.",
        )
    })?;
    let pairing_address = SocketAddr::new(peer_ip, remote_pairing_port);
    let mut remote_pairing = open_pairing_channel(pairing_address, &cancellation).await?;
    // Only this step uses the saved identity. Never replay it automatically.
    pairing_exchange(
        &cancellation,
        remote_pairing.validate_pairing(&mut pairing_file),
        LocationError::new(
            Stage::PairVerification,
            "The saved pairing could not be verified. Check the pairing file for this iPhone.",
        ),
    )
    .await?;

    let tunnel_port = connection_step(
        &cancellation,
        remote_pairing.create_tcp_listener(),
        LocationError::new(
            Stage::TunnelCreation,
            "The iPhone did not create its secure tunnel in time.",
        ),
        LocationError::new(
            Stage::TunnelCreation,
            "The iPhone could not create its secure tunnel.",
        ),
    )
    .await?;
    let tunnel_stream = connection_step(
        &cancellation,
        TcpStream::connect(SocketAddr::new(peer_ip, tunnel_port)),
        LocationError::new(
            Stage::TunnelConnection,
            "The device tunnel did not open the secure connection in time.",
        ),
        LocationError::recoverable(
            Stage::TunnelConnection,
            "WrapPin could not open the secure device tunnel.",
        ),
    )
    .await?;
    let tunnel = connection_step(
        &cancellation,
        connect_tls_psk_tunnel_native(tunnel_stream, remote_pairing.encryption_key()),
        LocationError::new(
            Stage::TunnelSecurity,
            "The encrypted device tunnel took too long to start.",
        ),
        LocationError::new(
            Stage::TunnelSecurity,
            "WrapPin could not secure the device tunnel.",
        ),
    )
    .await?;

    let client_ip: IpAddr = tunnel.info.client_address.parse().map_err(|_| {
        LocationError::new(
            Stage::TunnelSecurity,
            "The iPhone returned an invalid tunnel address.",
        )
    })?;
    let server_ip: IpAddr = tunnel.info.server_address.parse().map_err(|_| {
        LocationError::new(
            Stage::TunnelSecurity,
            "The iPhone returned an invalid service address.",
        )
    })?;
    let rsd_port = tunnel.info.server_rsd_port;
    let adapter = tcp::adapter::Adapter::new(Box::new(tunnel.into_inner()), client_ip, server_ip);
    let mut handle = adapter.to_async_handle();

    let rsd_stream = connection_step(
        &cancellation,
        handle.connect(rsd_port),
        LocationError::new(
            Stage::ServiceDirectory,
            "The iPhone's service directory took too long to respond.",
        ),
        LocationError::new(
            Stage::ServiceDirectory,
            "WrapPin could not open the iPhone's service directory.",
        ),
    )
    .await?;
    let mut handshake = connection_step(
        &cancellation,
        RsdHandshake::new(rsd_stream),
        LocationError::new(
            Stage::ServiceHandshake,
            "The iPhone's service handshake took too long.",
        ),
        LocationError::new(
            Stage::ServiceHandshake,
            "WrapPin could not complete the iPhone service handshake.",
        ),
    )
    .await?;
    let mut dvt = connection_step(
        &cancellation,
        RemoteServerClient::connect_rsd(&mut handle, &mut handshake),
        LocationError::new(
            Stage::LocationService,
            "The location service took too long to open.",
        ),
        LocationError::new(
            Stage::LocationService,
            "The iPhone did not make its location service available.",
        ),
    )
    .await?;
    connection_step(
        &cancellation,
        dvt.read_message(0),
        LocationError::new(
            Stage::LocationService,
            "The location service did not become ready in time.",
        ),
        LocationError::new(
            Stage::LocationService,
            "The iPhone's location service did not become ready.",
        ),
    )
    .await?;
    let mut location = connection_step(
        &cancellation,
        LocationSimulationClient::new(&mut dvt),
        LocationError::new(
            Stage::LocationService,
            "The location controls took too long to open.",
        ),
        LocationError::new(
            Stage::LocationService,
            "WrapPin could not open the iPhone's location controls.",
        ),
    )
    .await?;

    // Observe stop requests between writes, never by cancelling a write midway.
    // A timed-out write may leave an unread response: discard the channel and
    // preserve recovery in Swift rather than issuing `clear` on that channel.
    await_location_write(
        location.set(applied_coordinates.latitude, applied_coordinates.longitude),
        SESSION_TIMEOUT,
        Stage::LocationInitialWrite,
    )
    .await?;
    if let Some(callback) = started_callback {
        callback(callback_context as *mut c_void);
    }

    let mut last_refresh = Instant::now();
    while !cancellation.load(Ordering::Acquire) {
        sleep(Duration::from_millis(200)).await;
        if cancellation.load(Ordering::Acquire) {
            break;
        }
        let latest_coordinates = current_coordinates(&coordinates)?;
        if latest_coordinates != applied_coordinates
            || last_refresh.elapsed() >= Duration::from_secs(4)
        {
            await_location_write(
                location.set(latest_coordinates.latitude, latest_coordinates.longitude),
                SESSION_TIMEOUT,
                Stage::LocationActiveWrite,
            )
            .await?;
            applied_coordinates = latest_coordinates;
            last_refresh = Instant::now();
        }
    }

    await_location_clear(location.clear(), SESSION_TIMEOUT).await
}

// The initial handshake contains no pairing record. A TCP proxy can accept
// the connection and close it before the iPhone has even seen the request.
async fn open_pairing_channel(
    pairing_address: SocketAddr,
    cancellation: &Arc<AtomicBool>,
) -> Result<RemotePairingClient<RpPairingSocket<TcpStream>>, LocationError> {
    use LocationStage as Stage;

    let mut retried = false;
    loop {
        check_location_cancellation(cancellation)?;
        let stream = connection_step(
            cancellation,
            TcpStream::connect(pairing_address),
            LocationError::recoverable(
                Stage::VpnConnection,
                "The device tunnel did not make the iPhone connection available in time.",
            ),
            LocationError::recoverable(
                Stage::VpnConnection,
                "WrapPin could not reach the iPhone through the device tunnel.",
            ),
        )
        .await?;

        let socket = RpPairingSocket::new(stream);
        let mut remote_pairing = RemotePairingClient::new(socket, DEFAULT_HOST_NAME);
        let result = pairing_exchange(
            cancellation,
            remote_pairing.attempt_pair_verify(),
            LocationError::new(
                Stage::VpnConnection,
                "The device tunnel did not return a valid pairing handshake. Check the tunnel settings.",
            ),
        )
        .await;
        match result {
            Ok(_) => return Ok(remote_pairing),
            Err(error) if !retried && error.recoverable => {
                retried = true;
                drop(remote_pairing);
                tokio::select! {
                    _ = sleep(Duration::from_millis(350)) => {}
                    _ = wait_for_cancellation(Arc::clone(cancellation)) => return Err(LocationError::cancelled()),
                }
            }
            Err(error) => return Err(error),
        }
    }
}

async fn pairing_exchange<T>(
    cancellation: &Arc<AtomicBool>,
    operation: impl std::future::Future<Output = Result<T, IdeviceError>>,
    failed: LocationError,
) -> Result<T, LocationError> {
    check_location_cancellation(cancellation)?;
    tokio::select! {
        outcome = timeout(SESSION_TIMEOUT, operation) => {
            outcome.map_err(|_| LocationError::new(
                LocationStage::VpnConnection,
                "The device tunnel timed out during pairing. Reconnect the tunnel and try again.",
            ))?.map_err(|error| {
                if matches!(&error, IdeviceError::Socket(io) if matches!(
                    io.kind(),
                    std::io::ErrorKind::UnexpectedEof
                        | std::io::ErrorKind::ConnectionReset
                        | std::io::ErrorKind::ConnectionAborted
                        | std::io::ErrorKind::BrokenPipe
                )) {
                    LocationError::recoverable(
                        LocationStage::VpnConnection,
                        "The device tunnel disconnected during pairing. Check the tunnel settings and retry.",
                    ).with_detail(&error)
                } else if matches!(&error, IdeviceError::Socket(_)) {
                    LocationError::new(
                        LocationStage::VpnConnection,
                        "The device tunnel disconnected during pairing. Check the tunnel settings and retry.",
                    ).with_detail(&error)
                } else {
                    failed.with_detail(&error)
                }
            })
        }
        _ = wait_for_cancellation(Arc::clone(cancellation)) => Err(LocationError::cancelled()),
    }
}

/// Runs one step of connection setup, bounded by the session timeout and
/// abandoned as soon as the session is cancelled. Nothing has been written to
/// the device's location yet, so dropping the step leaves nothing to restore.
async fn connection_step<T, E: FailureDetail>(
    cancellation: &Arc<AtomicBool>,
    operation: impl std::future::Future<Output = Result<T, E>>,
    timed_out: LocationError,
    failed: LocationError,
) -> Result<T, LocationError> {
    tokio::select! {
        outcome = timeout(SESSION_TIMEOUT, operation) => {
            outcome.map_err(|_| timed_out)?.map_err(|error| failed.with_detail(&error))
        }
        _ = wait_for_cancellation(Arc::clone(cancellation)) => Err(LocationError::cancelled()),
    }
}

async fn await_location_write<E: FailureDetail>(
    operation: impl std::future::Future<Output = Result<(), E>>,
    deadline: Duration,
    stage: LocationStage,
) -> Result<(), LocationError> {
    let (timed_out, failed) = match stage {
        LocationStage::LocationInitialWrite => (
            LocationError::new(
                LocationStage::LocationInitialWrite,
                "The iPhone did not confirm the selected location in time.",
            ),
            LocationError::new(
                LocationStage::LocationInitialWrite,
                "The iPhone did not accept the selected location.",
            ),
        ),
        _ => (
            LocationError::new(
                LocationStage::LocationActiveWrite,
                "The iPhone did not confirm updating the location in time.",
            ),
            LocationError::new(
                LocationStage::LocationActiveWrite,
                "The iPhone ended the active location session.",
            ),
        ),
    };
    timeout(deadline, operation)
        .await
        .map_err(|_| timed_out)?
        .map_err(|error| failed.with_detail(&error))
}

async fn await_location_clear<E: FailureDetail>(
    operation: impl std::future::Future<Output = Result<(), E>>,
    deadline: Duration,
) -> Result<(), LocationError> {
    timeout(deadline, operation)
        .await
        .map_err(|_| {
            LocationError::new(
                LocationStage::LocationRestore,
                "The iPhone did not confirm stopping location simulation in time.",
            )
        })?
        .map_err(|error| {
            LocationError::new(
                LocationStage::LocationRestore,
                "WrapPin could not confirm stopping location simulation.",
            )
            .with_detail(&error)
        })
}

fn current_coordinates(
    coordinates: &Arc<Mutex<LocationCoordinates>>,
) -> Result<LocationCoordinates, LocationError> {
    let current = coordinates.lock().map_err(|_| {
        LocationError::new(
            LocationStage::LocationActiveWrite,
            "WrapPin could not update the active location.",
        )
    })?;
    LocationCoordinates::validated(current.latitude, current.longitude)
        .map_err(|message| LocationError::new(LocationStage::Unknown, message))
}

fn check_location_cancellation(cancelled: &Arc<AtomicBool>) -> Result<(), LocationError> {
    if cancelled.load(Ordering::Acquire) {
        Err(LocationError::cancelled())
    } else {
        Ok(())
    }
}

async fn wait_for_cancellation(cancelled: Arc<AtomicBool>) {
    while !cancelled.load(Ordering::Acquire) {
        sleep(Duration::from_millis(150)).await;
    }
}

fn publish_ready_callback(
    callbacks: &CallbackSet,
    service_identifier: &str,
    port: u16,
    host_info: &PairableHostInfo,
) {
    let Some(callback) = callbacks.ready else {
        return;
    };
    let Ok(service_identifier) = CString::new(service_identifier) else {
        return;
    };

    let records = host_info.mdns_txt_records(service_identifier.to_str().unwrap_or_default());
    let keys: Vec<CString> = records
        .iter()
        .filter_map(|(key, _)| CString::new(key.as_str()).ok())
        .collect();
    let values: Vec<CString> = records
        .iter()
        .filter_map(|(_, value)| CString::new(value.as_str()).ok())
        .collect();

    if keys.len() != records.len() || values.len() != records.len() {
        return;
    }

    let key_pointers: Vec<*const c_char> = keys.iter().map(|value| value.as_ptr()).collect();
    let value_pointers: Vec<*const c_char> = values.iter().map(|value| value.as_ptr()).collect();

    callback(
        callbacks.context,
        service_identifier.as_ptr(),
        port,
        key_pointers.as_ptr(),
        value_pointers.as_ptr(),
        records.len(),
    );
}

fn friendly_pairing_error(raw: &str) -> String {
    let lowercased = raw.to_lowercase();
    if lowercased.contains("srp") || lowercased.contains("auth") {
        "The code was not accepted. Start pairing again and enter the new code.".to_string()
    } else if lowercased.contains("connection")
        || lowercased.contains("broken pipe")
        || lowercased.contains("unexpected eof")
    {
        "The iPhone ended the pairing connection. Start pairing again when you are ready."
            .to_string()
    } else {
        "The iPhone could not finish pairing. Please try again.".to_string()
    }
}

unsafe fn optional_c_string(value: *const c_char, fallback: &str) -> String {
    if value.is_null() {
        return fallback.to_string();
    }

    unsafe { CStr::from_ptr(value) }
        .to_str()
        .ok()
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .unwrap_or(fallback)
        .to_string()
}

unsafe fn write_success(result: &mut RemotePairingResult, completed: CompletedPairing) {
    result.device_name = owned_c_string(completed.device_name);
    result.device_model = owned_c_string(completed.device_model);
    result.device_udid = owned_c_string(completed.device_udid);

    let (pairing_record, pairing_record_length) = owned_byte_buffer(completed.pairing_record);
    result.pairing_record = pairing_record;
    result.pairing_record_length = pairing_record_length;

    let (host_alt_irk, host_alt_irk_length) = owned_byte_buffer(completed.host_alt_irk);
    result.host_alt_irk = host_alt_irk;
    result.host_alt_irk_length = host_alt_irk_length;
}

fn owned_c_string(value: impl Into<Vec<u8>>) -> *mut c_char {
    CString::new(value).unwrap_or_default().into_raw()
}

fn owned_byte_buffer(value: Vec<u8>) -> (*mut u8, usize) {
    let mut value = value.into_boxed_slice();
    let length = value.len();
    let pointer = value.as_mut_ptr();
    std::mem::forget(value);
    (pointer, length)
}

unsafe fn destroy_byte_buffer(pointer: *mut u8, length: usize) {
    if !pointer.is_null() && length > 0 {
        unsafe { ptr::write_bytes(pointer, 0, length) };
        let slice = ptr::slice_from_raw_parts_mut(pointer, length);
        unsafe { drop(Box::from_raw(slice)) };
    }
}

#[cfg(test)]
mod handshake_tests {
    use super::*;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    async fn receive_handshake(listener: &TcpListener) -> TcpStream {
        let (mut stream, _) = listener.accept().await.unwrap();
        let mut magic = [0; 9];
        stream.read_exact(&mut magic).await.unwrap();
        assert_eq!(&magic, b"RPPairing");
        let mut body = vec![0; stream.read_u16().await.unwrap() as usize];
        stream.read_exact(&mut body).await.unwrap();
        let request = String::from_utf8(body).unwrap();
        assert!(request.contains("attemptPairVerify"));
        assert!(!request.contains("verifyManualPairing"));
        stream
    }

    async fn reply(stream: &mut TcpStream, body: &[u8]) {
        stream.write_all(b"RPPairing").await.unwrap();
        stream.write_u16(body.len() as u16).await.unwrap();
        stream.write_all(body).await.unwrap();
    }

    #[tokio::test]
    async fn early_eof_reopens_a_fresh_socket_once() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let address = listener.local_addr().unwrap();
        let server = async {
            drop(receive_handshake(&listener).await);
            let mut second = receive_handshake(&listener).await;
            reply(
                &mut second,
                br#"{"response":{"_1":{"handshake":{"_0":{}}}}}"#,
            )
            .await;
        };
        let cancelled = Arc::new(AtomicBool::new(false));
        let client = open_pairing_channel(address, &cancelled);
        timeout(Duration::from_secs(3), async {
            let (_, result) = tokio::join!(server, client);
            assert!(result.is_ok());
        })
        .await
        .unwrap();
    }

    #[tokio::test]
    async fn persistent_eof_is_a_recoverable_tunnel_error() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let address = listener.local_addr().unwrap();
        let server = async {
            for _ in 0..2 {
                drop(receive_handshake(&listener).await);
            }
        };
        let cancelled = Arc::new(AtomicBool::new(false));
        let client = open_pairing_channel(address, &cancelled);
        timeout(Duration::from_secs(3), async {
            let (_, result) = tokio::join!(server, client);
            let error = result.err().unwrap();
            assert_eq!(error.stage, LocationStage::VpnConnection);
            assert!(error.recoverable);
            assert_eq!(
                error.detail.as_deref(),
                Some("idevice Socket 1: io UnexpectedEof")
            );
        })
        .await
        .unwrap();
    }

    #[tokio::test]
    async fn diagnostics_reject_tcp_only_and_accept_a_handshake_without_verification() {
        for valid in [false, true] {
            let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
            let port = listener.local_addr().unwrap().port();
            let probe = tokio::task::spawn_blocking(move || unsafe {
                wp_probe_pairing_service(c"127.0.0.1".as_ptr(), port)
            });
            let server = async {
                if valid {
                    let mut stream = receive_handshake(&listener).await;
                    reply(
                        &mut stream,
                        br#"{"response":{"_1":{"handshake":{"_0":{}}}}}"#,
                    )
                    .await;
                    // The diagnostic must close without sending an identity.
                    assert_eq!(stream.read(&mut [0u8; 1]).await.unwrap(), 0);
                } else {
                    drop(receive_handshake(&listener).await);
                    drop(receive_handshake(&listener).await);
                }
            };
            timeout(Duration::from_secs(4), server).await.unwrap();
            assert_eq!(probe.await.unwrap(), i32::from(valid));
        }
    }

    #[tokio::test]
    async fn invalid_handshake_does_not_trigger_a_retry() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let address = listener.local_addr().unwrap();
        let server = async {
            let mut stream = receive_handshake(&listener).await;
            reply(&mut stream, b"{}").await;
        };
        let cancelled = Arc::new(AtomicBool::new(false));
        let client = open_pairing_channel(address, &cancelled);
        timeout(Duration::from_secs(2), async {
            let (_, result) = tokio::join!(server, client);
            let error = result.err().unwrap();
            assert_eq!(error.stage, LocationStage::VpnConnection);
            assert!(!error.recoverable);
        })
        .await
        .unwrap();
    }

    #[tokio::test]
    async fn verification_rejection_remains_terminal() {
        let cancelled = Arc::new(AtomicBool::new(false));
        let failure = LocationError::new(LocationStage::PairVerification, "verification failed");
        let result = pairing_exchange(
            &cancelled,
            std::future::ready(Err::<(), _>(IdeviceError::UnexpectedResponse(
                "private".into(),
            ))),
            failure,
        )
        .await
        .unwrap_err();
        assert_eq!(result.stage, LocationStage::PairVerification);
        assert!(!result.recoverable);
        assert!(!result.detail.unwrap().contains("private"));
    }
}

#[cfg(test)]
mod location_write_tests {
    use super::*;

    #[tokio::test(start_paused = true)]
    async fn initial_write_has_a_deadline() {
        let error = await_location_write(
            std::future::pending::<Result<(), ()>>(),
            SESSION_TIMEOUT,
            LocationStage::LocationInitialWrite,
        )
        .await
        .unwrap_err();
        assert_eq!(error.stage, LocationStage::LocationInitialWrite);
        assert_eq!(
            error.message,
            "The iPhone did not confirm the selected location in time."
        );
        assert!(!error.recoverable);
    }

    #[tokio::test(start_paused = true)]
    async fn active_write_has_a_deadline() {
        let error = await_location_write(
            std::future::pending::<Result<(), ()>>(),
            SESSION_TIMEOUT,
            LocationStage::LocationActiveWrite,
        )
        .await
        .unwrap_err();
        assert_eq!(error.stage, LocationStage::LocationActiveWrite);
        assert_eq!(
            error.message,
            "The iPhone did not confirm updating the location in time."
        );
        assert!(!error.recoverable);
    }

    #[tokio::test]
    async fn write_success_and_errors_keep_the_original_stage() {
        for stage in [
            LocationStage::LocationInitialWrite,
            LocationStage::LocationActiveWrite,
        ] {
            assert!(
                await_location_write(std::future::ready(Ok::<(), ()>(())), SESSION_TIMEOUT, stage)
                    .await
                    .is_ok()
            );
            let error = await_location_write(
                std::future::ready(Err::<(), ()>(())),
                SESSION_TIMEOUT,
                stage,
            )
            .await
            .unwrap_err();
            assert_eq!(error.stage, stage);
        }
    }
}

#[cfg(test)]
mod restoration_tests {
    use super::*;

    #[tokio::test]
    async fn clear_success_is_acknowledged() {
        let cleared = await_location_clear(
            std::future::ready(Ok::<(), ()>(())),
            Duration::from_millis(10),
        );
        assert!(cleared.await.is_ok());
    }

    #[tokio::test]
    async fn clear_error_is_not_success() {
        let error = await_location_clear(
            std::future::ready(Err::<(), ()>(())),
            Duration::from_millis(10),
        )
        .await
        .unwrap_err();
        assert_eq!(error.stage, LocationStage::LocationRestore);
        assert_eq!(
            error.message,
            "WrapPin could not confirm stopping location simulation."
        );
    }

    #[tokio::test]
    async fn clear_has_a_deadline() {
        let error = await_location_clear(
            std::future::pending::<Result<(), ()>>(),
            Duration::from_millis(1),
        )
        .await
        .unwrap_err();
        assert_eq!(error.stage, LocationStage::LocationRestore);
        assert_eq!(
            error.message,
            "The iPhone did not confirm stopping location simulation in time."
        );
    }
}

#[cfg(test)]
mod connection_step_tests {
    use super::*;

    const TIMED_OUT: LocationError = LocationError::new(LocationStage::TunnelCreation, "timed out");
    const FAILED: LocationError =
        LocationError::recoverable(LocationStage::TunnelConnection, "failed");

    #[tokio::test]
    async fn success_passes_the_value_through() {
        let cancellation = Arc::new(AtomicBool::new(false));
        let value = connection_step(
            &cancellation,
            std::future::ready(Ok::<u16, ()>(7)),
            TIMED_OUT,
            FAILED,
        )
        .await;
        assert_eq!(value, Ok(7));
    }

    #[tokio::test]
    async fn failure_keeps_its_stage_and_recoverability() {
        let cancellation = Arc::new(AtomicBool::new(false));
        let error = connection_step(
            &cancellation,
            std::future::ready(Err::<(), ()>(())),
            TIMED_OUT,
            FAILED,
        )
        .await
        .unwrap_err();
        assert_eq!(error, FAILED);
        assert!(error.recoverable);
    }

    #[tokio::test(start_paused = true)]
    async fn a_stalled_step_times_out() {
        let cancellation = Arc::new(AtomicBool::new(false));
        let error = connection_step(
            &cancellation,
            std::future::pending::<Result<(), ()>>(),
            TIMED_OUT,
            FAILED,
        )
        .await
        .unwrap_err();
        assert_eq!(error, TIMED_OUT);
    }

    #[tokio::test(start_paused = true)]
    async fn cancelling_abandons_a_stalled_step_before_its_timeout() {
        let cancellation = Arc::new(AtomicBool::new(false));
        let canceller = Arc::clone(&cancellation);
        tokio::spawn(async move {
            sleep(Duration::from_secs(1)).await;
            canceller.store(true, Ordering::Release);
        });

        let started = Instant::now();
        let error = connection_step(
            &cancellation,
            std::future::pending::<Result<(), ()>>(),
            TIMED_OUT,
            FAILED,
        )
        .await
        .unwrap_err();
        assert_eq!(error.stage, LocationStage::Cancelled);
        assert!(started.elapsed() < SESSION_TIMEOUT);
    }

    #[tokio::test]
    async fn failure_keeps_only_the_underlying_error_kind() {
        let cancellation = Arc::new(AtomicBool::new(false));
        let error = connection_step(
            &cancellation,
            std::future::ready(Err::<(), _>(IdeviceError::UnexpectedResponse(
                "device-provided text".into(),
            ))),
            TIMED_OUT,
            FAILED,
        )
        .await
        .unwrap_err();
        assert_eq!(error.message, FAILED.message);
        let detail = error.detail.unwrap();
        assert!(detail.starts_with("idevice UnexpectedResponse "));
        assert!(!detail.contains("device-provided"));
    }

    #[test]
    fn socket_failures_report_the_io_kind() {
        let error = IdeviceError::Socket(std::io::Error::from(std::io::ErrorKind::ConnectionReset));
        let detail = error.failure_detail().unwrap();
        assert!(detail.starts_with("idevice Socket "));
        assert!(detail.ends_with("io ConnectionReset"));
    }
}

#[cfg(test)]
mod pairing_reset_tests {
    use super::*;

    #[test]
    fn new_setup_rotates_identity_and_keys_but_record_roundtrip_keeps_them() {
        let a = fresh_pairing_record("WrapPin");
        let b = fresh_pairing_record("WrapPin");
        assert_ne!(a.identifier, b.identifier);
        assert_ne!(a.public_key_bytes(), b.public_key_bytes());
        let restored = RpPairingFile::from_bytes(&a.to_bytes()).unwrap();
        assert_eq!(restored.identifier, a.identifier);
        assert_eq!(restored.public_key_bytes(), a.public_key_bytes());
    }

    #[tokio::test]
    async fn advertised_port_accepts_both_address_families() {
        let listener = pairing_listener().unwrap();
        let port = listener.local_addr().unwrap().port();
        for host in ["127.0.0.1", "::1"] {
            let _client = timeout(Duration::from_secs(2), TcpStream::connect((host, port)))
                .await
                .unwrap()
                .unwrap();
            let _accepted = timeout(Duration::from_secs(2), listener.accept())
                .await
                .unwrap()
                .unwrap();
        }
    }

    #[test]
    fn cancellation_before_worker_starts_is_not_lost() {
        let session = wp_remote_pairing_session_create();
        unsafe {
            wp_remote_pairing_session_cancel(session);
            let mut result = RemotePairingResult::empty();
            let code = wp_remote_pairing_session_run(
                session,
                ptr::null(),
                ptr::null(),
                None,
                None,
                None,
                ptr::null_mut(),
                &mut result,
            );
            assert_eq!(code, 1);
            assert_eq!(
                CStr::from_ptr(result.error_message).to_str().unwrap(),
                CANCELLED_ERROR
            );
            wp_remote_pairing_result_destroy(&mut result);
            wp_remote_pairing_session_destroy(session);
        }
    }
}
