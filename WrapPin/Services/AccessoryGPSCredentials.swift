#if os(iOS)
import Foundation
import Security

struct AccessoryGPSCredentials: Codable, Equatable {
    let certificate: Data
    let privateKey: Data

    func identity() throws -> AccessoryGPSIdentity {
        try AccessoryGPSIdentity(certificate: certificate, privateKey: privateKey)
    }

    static func load(certificate: URL, privateKey: URL) throws -> Self {
        func read(_ url: URL, limit: Int) throws -> Data {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            guard let data = try handle.read(upToCount: limit + 1), data.count <= limit else {
                throw AccessoryGPSError.invalidIdentity
            }
            return data
        }
        return Self(certificate: try read(certificate, limit: 64_000), privateKey: try read(privateKey, limit: 2_048))
    }

    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.suversal.wrappin.accessory-gps",
        kSecAttrAccount as String: "mfi-v3"
    ]

    static func stored() throws -> Self? {
        var query = query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw keychainError(status) }
        return try PropertyListDecoder().decode(Self.self, from: data)
    }

    func save() throws {
        _ = try identity()
        let previous = try Self.stored()
        if previous == self { return }
        try write()
        do {
            guard try Self.stored() == self else { throw AccessoryGPSError.invalidIdentity }
        } catch {
            if let previous { try previous.write() } else { try Self.remove() }
            throw error
        }
    }

    private func write() throws {
        let data = try PropertyListEncoder().encode(self)
        let attributes = [kSecValueData as String: data]
        let update = SecItemUpdate(Self.query as CFDictionary, attributes as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw Self.keychainError(update) }
        var query = Self.query
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let add = SecItemAdd(query as CFDictionary, nil)
        guard add == errSecSuccess else { throw Self.keychainError(add) }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw keychainError(status) }
    }

    private static func keychainError(_ status: OSStatus) -> NSError {
        NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [
            NSLocalizedDescriptionKey: String(localized: "Could not access MFi credentials in Keychain (\(status)).")
        ])
    }
}
#endif
