#if !os(tvOS)  // Apple TV has no Contacts.
import Contacts
import ContactsUI
import SwiftUI

/** Which of a contact's values the picker offers: phone numbers and email addresses, or email addresses only. */
enum ContactField {
    case phoneOrEmail, email

    var keys: [String] {
        self == .email ? [CNContactEmailAddressesKey] : [CNContactPhoneNumbersKey, CNContactEmailAddressesKey]
    }

    /** The value to use when a whole contact is picked: a phone number first for Messages, else an email address. */
    func value(of contact: CNContact) -> String? {
        if self == .phoneOrEmail, contact.isKeyAvailable(CNContactPhoneNumbersKey),
           let phone = contact.phoneNumbers.first {
            return phone.value.stringValue
        }
        if contact.isKeyAvailable(CNContactEmailAddressesKey), let email = contact.emailAddresses.first {
            return email.value as String
        }
        return nil
    }

    static func value(of property: CNContactProperty) -> String? {
        if let phone = property.value as? CNPhoneNumber { return phone.stringValue }
        return property.value as? String
    }
}

/**
 A Contacts button: opens the system contact picker and hands back the chosen phone number or email address.
 The system picker shows the address book without asking for Contacts access on iPhone and iPad.
 */
struct ContactPickerButton: View {
    let field: ContactField
    let onPick: (String) -> Void
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Image(systemName: "person.crop.circle.badge.plus")
        }
        .buttonStyle(.borderless)
        .help("Choose from Contacts")
        .accessibilityLabel("Choose from Contacts")
        .background(ContactPickerPresenter(isPresented: $showing, field: field, onPick: onPick))
    }
}

#if os(iOS)
/** Presents CNContactPickerViewController from a zero-size controller behind the button. */
private struct ContactPickerPresenter: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let field: ContactField
    let onPick: (String) -> Void

    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        context.coordinator.parent = self
        guard isPresented, !context.coordinator.presenting else { return }
        context.coordinator.presenting = true
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.displayedPropertyKeys = field.keys
        switch field {
        case .email:
            picker.predicateForEnablingContact = NSPredicate(format: "emailAddresses.@count > 0")
            picker.predicateForSelectionOfContact = NSPredicate(format: "emailAddresses.@count == 1")
        case .phoneOrEmail:
            picker.predicateForEnablingContact = NSPredicate(format: "emailAddresses.@count > 0 OR phoneNumbers.@count > 0")
            picker.predicateForSelectionOfContact = NSPredicate(
                format: "(phoneNumbers.@count == 1 AND emailAddresses.@count == 0) OR (phoneNumbers.@count == 0 AND emailAddresses.@count == 1)")
        }
        DispatchQueue.main.async { host.present(picker, animated: true) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        var parent: ContactPickerPresenter
        var presenting = false
        init(_ parent: ContactPickerPresenter) { self.parent = parent }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            if let value = parent.field.value(of: contact) { parent.onPick(value) }
            finish()
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contactProperty: CNContactProperty) {
            if let value = ContactField.value(of: contactProperty) { parent.onPick(value) }
            finish()
        }

        func contactPickerDidCancel(_ picker: CNContactPickerViewController) { finish() }

        private func finish() {
            presenting = false
            parent.isPresented = false
        }
    }
}
#else
/** Shows the Mac's CNContactPicker popover below the button. */
private struct ContactPickerPresenter: NSViewRepresentable {
    @Binding var isPresented: Bool
    let field: ContactField
    let onPick: (String) -> Void

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.parent = self
        guard isPresented, context.coordinator.picker == nil else { return }
        let picker = CNContactPicker()
        picker.displayedKeys = field.keys
        picker.delegate = context.coordinator
        context.coordinator.picker = picker
        DispatchQueue.main.async { picker.showRelative(to: view.bounds, of: view, preferredEdge: .maxY) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        var parent: ContactPickerPresenter
        var picker: CNContactPicker?
        init(_ parent: ContactPickerPresenter) { self.parent = parent }

        func contactPicker(_ picker: CNContactPicker, didSelect contact: CNContact) {
            if let value = parent.field.value(of: contact) { parent.onPick(value) }
            picker.close()
        }

        func contactPicker(_ picker: CNContactPicker, didSelect contactProperty: CNContactProperty) {
            if let value = ContactField.value(of: contactProperty) { parent.onPick(value) }
            picker.close()
        }

        func contactPickerDidClose(_ picker: CNContactPicker) {
            self.picker = nil
            parent.isPresented = false
        }
    }
}
#endif

/** Addresses used in Send email or iMessage, newest first, kept across restarts. */
enum RecentAddresses {
    static let key = "sendRecentAddresses"
    static let maximum = 12

    static func list(_ stored: String) -> [String] {
        stored.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    static func adding(_ address: String, to stored: String) -> String {
        let trimmed = address.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return stored }
        let rest = list(stored).filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        return ([trimmed] + rest).prefix(maximum).joined(separator: "\n")
    }
}

/** One phone number or email address of a contact, for suggestions under the To field. */
struct ContactAddress: Identifiable, Hashable {
    let name: String
    let value: String
    let isEmail: Bool
    var id: String { name + "\u{1F}" + value }
}

/**
 * The address book, read once Contacts access is granted, so typing in To suggests matching people. Access is
 * asked for when Send email opens; without it the Contacts button (the system picker) still works.
 */
@MainActor
final class ContactDirectory: ObservableObject {
    static let shared = ContactDirectory()
    @Published private(set) var addresses: [ContactAddress] = []
    @Published private(set) var access: CNAuthorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
    private var loaded = false

    var canRead: Bool {
        if access == .authorized { return true }
        #if os(iOS)
        if #available(iOS 18.0, *), access == .limited { return true }
        #endif
        return false
    }

    /** Asks for access the first time, then loads the addresses (once per launch). */
    func prepare() async {
        if access == .notDetermined {
            _ = try? await CNContactStore().requestAccess(for: .contacts)
            access = CNContactStore.authorizationStatus(for: .contacts)
        }
        guard canRead, !loaded else { return }
        loaded = true
        addresses = await Task.detached(priority: .userInitiated) { Self.readAll() }.value
    }

    nonisolated private static func readAll() -> [ContactAddress] {
        let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactOrganizationNameKey,
                    CNContactNicknameKey, CNContactPhoneNumbersKey, CNContactEmailAddressesKey] as [CNKeyDescriptor]
        var found: [ContactAddress] = []
        try? CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { contact, _ in
            var name = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
            if name.isEmpty { name = contact.organizationName }
            if !contact.nickname.isEmpty { name += name.isEmpty ? contact.nickname : " (\(contact.nickname))" }
            for email in contact.emailAddresses {
                found.append(ContactAddress(name: name, value: email.value as String, isEmail: true))
            }
            for phone in contact.phoneNumbers {
                found.append(ContactAddress(name: name, value: phone.value.stringValue, isEmail: false))
            }
        }
        return found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /** Up to [limit] addresses whose name or value matches what was typed (wildcards allowed). */
    func matches(_ typed: String, emailOnly: Bool, limit: Int = 8) -> [ContactAddress] {
        let text = typed.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        let pattern = SearchPattern(text.contains("*") || text.contains("?") ? text : "*\(text)*")
        return Array(addresses.lazy.filter { (!emailOnly || $0.isEmail) && (pattern.matches($0.name) || pattern.matches($0.value)) }
            .prefix(limit))
    }
}
#endif
