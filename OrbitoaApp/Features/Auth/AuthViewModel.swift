import AuthenticationServices
import Foundation
import Observation
import SwiftData

/// Validation errors returned when checking user-supplied email addresses.
public enum AuthEmailValidationError: Error, Equatable, Sendable {
    case empty
    case tooLong
    case invalidFormat

    public var message: String {
        switch self {
        case .empty:
            return "Please enter your email address."
        case .tooLong:
            return "That email address is too long."
        case .invalidFormat:
            return "Please enter a valid email address (for example, alex@domain.com)."
        }
    }
}

/// Pure, Sendable RFC-like email normalizer and validator.
public enum AuthEmailValidator: Sendable {
    private static let allowedLocalScalars = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.!#$%&'*+/=?^_`{|}~-"
    )

    /// Trims surrounding whitespace/newlines and lowercases the email address.
    public static func normalize(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Returns `true` when `email` satisfies RFC-like local and domain syntax rules.
    public static func isValid(_ email: String) -> Bool {
        if case .success = validate(email) {
            return true
        }
        return false
    }

    /// Validates and normalizes `email`, returning either a normalized address or a typed error.
    public static func validate(_ email: String) -> Result<String, AuthEmailValidationError> {
        let normalized = normalize(email)
        guard !normalized.isEmpty else {
            return .failure(.empty)
        }
        guard normalized.count <= 254 else {
            return .failure(.tooLong)
        }
        guard !normalized.contains(where: \.isWhitespace) else {
            return .failure(.invalidFormat)
        }

        let parts = normalized.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            return .failure(.invalidFormat)
        }

        let local = String(parts[0])
        let domain = String(parts[1])
        guard isValidLocalPart(local), isValidDomainPart(domain) else {
            return .failure(.invalidFormat)
        }
        return .success(normalized)
    }

    private static func isValidLocalPart(_ local: String) -> Bool {
        guard (1...64).contains(local.count),
              !local.hasPrefix("."),
              !local.hasSuffix("."),
              !local.contains("..") else {
            return false
        }
        return local.unicodeScalars.allSatisfy { allowedLocalScalars.contains($0) }
    }

    private static func isValidDomainPart(_ domain: String) -> Bool {
        guard (3...253).contains(domain.count),
              !domain.hasPrefix("."),
              !domain.hasSuffix("."),
              !domain.contains("..") else {
            return false
        }
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else {
            return false
        }
        guard labels.allSatisfy({ isValidDomainLabel(String($0)) }) else {
            return false
        }
        guard let tld = labels.last, tld.count >= 2 else {
            return false
        }
        return tld.allSatisfy { $0.isASCII && $0.isLetter }
    }

    private static func isValidDomainLabel(_ label: String) -> Bool {
        guard (1...63).contains(label.count),
              let first = label.first,
              let last = label.last,
              isASCIIAlphanumeric(first),
              isASCIIAlphanumeric(last) else {
            return false
        }
        return label.allSatisfy { isASCIIAlphanumeric($0) || $0 == "-" }
    }

    private static func isASCIIAlphanumeric(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber)
    }
}

/// Manages Sign in with Apple, email sign-in, guest continuation, sign-out, and account reset.
@Observable
@MainActor
public final class AuthViewModel {
    public var emailInput: String = ""
    public var passwordInput: String = ""
    public var displayNameInput: String = ""
    public private(set) var isLoading: Bool = false
    public private(set) var errorMessage: String?
    public private(set) var statusMessage: String?

    public func clearFeedback() {
        errorMessage = nil
        statusMessage = nil
    }
    public var isShowingSignOutConfirmation: Bool = false
    public var isShowingDeleteConfirmation: Bool = false

    private let minimumPasswordLength = 8

    public init() {}

    /// Processes an `ASAuthorization` result without requiring immediate persistence context.
    public func signInWithAppleResult(_ result: Result<ASAuthorization, any Error>) {
        errorMessage = nil
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                errorMessage = "Apple sign-in returned an unsupported credential."
                return
            }
            if let email = credential.email {
                emailInput = AuthEmailValidator.normalize(email)
            }
            if let formattedName = formatDisplayName(from: credential.fullName) {
                displayNameInput = formattedName
            }
            statusMessage = "Apple ID verified."
        case .failure(let error):
            if let authError = error as? ASAuthorizationError, authError.code == .canceled {
                return
            }
            errorMessage = "Apple sign-in couldn't complete. Please try again or use email."
        }
    }

    /// Processes Sign in with Apple and persists authenticated state onto `profile` in `context`.
    public func signInWithAppleResult(
        _ result: Result<ASAuthorization, any Error>,
        profile: UserProfile,
        context: ModelContext
    ) {
        signInWithAppleResult(result)
        guard case .success(let authorization) = result,
              let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
            return
        }
        do {
            try applyAppleCredential(
                userIdentifier: credential.user,
                email: credential.email,
                fullName: credential.fullName,
                profile: profile,
                context: context
            )
        } catch {
            errorMessage = "Signed in with Apple, but couldn't save your profile locally."
        }
    }

    /// Applies verified Apple credential fields onto `UserProfile` and persists the `ModelContext`.
    public func applyAppleCredential(
        userIdentifier: String,
        email: String?,
        fullName: PersonNameComponents?,
        profile: UserProfile,
        context: ModelContext
    ) throws {
        guard !userIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "Missing Apple account identifier."
            return
        }

        if let email {
            let normalized = AuthEmailValidator.normalize(email)
            if !normalized.isEmpty {
                profile.email = normalized
            }
        }
        if let formattedName = formatDisplayName(from: fullName) {
            profile.displayName = formattedName
        } else if profile.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            profile.displayName = "Orbitoa Friend"
        }

        profile.isAuthenticated = true
        profile.authProvider = "apple"
        errorMessage = nil
        statusMessage = "Signed in with Apple."
        try context.save()
    }

    /// Validates email and password and signs in locally onto `profile`.
    @discardableResult
    public func signInWithEmail(
        email: String,
        password: String,
        profile: UserProfile,
        context: ModelContext
    ) -> Bool {
        errorMessage = nil

        let validatedEmail: String
        switch AuthEmailValidator.validate(email) {
        case .success(let normalized):
            validatedEmail = normalized
        case .failure(let validationError):
            errorMessage = validationError.message
            return false
        }

        let trimmedPassword = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedPassword.count >= minimumPasswordLength else {
            errorMessage = "Password must be at least \(minimumPasswordLength) characters."
            return false
        }

        profile.email = validatedEmail
        profile.displayName = resolvedDisplayName(
            preferred: displayNameInput,
            fallbackEmail: validatedEmail,
            existing: profile.displayName
        )
        profile.isAuthenticated = true
        profile.authProvider = "email"

        do {
            try context.save()
        } catch {
            errorMessage = "Couldn't save your sign-in locally. Please try again."
            return false
        }

        emailInput = validatedEmail
        passwordInput = ""
        statusMessage = "Signed in as \(validatedEmail)."
        return true
    }

    /// Marks the profile as continuing locally as a guest without authentication.
    public func continueAsGuest(profile: UserProfile, context: ModelContext) {
        errorMessage = nil
        profile.isAuthenticated = false
        profile.authProvider = "guest"
        context.orbitoaSave(operation: "AuthViewModel")
        statusMessage = "Continuing as guest."
    }

    /// Signs out the current session while keeping local tasks and routines intact.
    public func signOut(profile: UserProfile, context: ModelContext) {
        errorMessage = nil
        profile.isAuthenticated = false
        profile.authProvider = "local"
        profile.email = ""
        profile.displayName = "Orbitoa Friend"
        emailInput = ""
        passwordInput = ""
        displayNameInput = ""
        context.orbitoaSave(operation: "AuthViewModel")
        statusMessage = "Signed out."
    }

    /// Permanently resets all local SwiftData records via `OrbitoaSeedStore.resetAllData(in:)`.
    public func deleteAccount(profile: UserProfile, context: ModelContext) throws {
        errorMessage = nil
        profile.isAuthenticated = false
        profile.authProvider = "local"
        profile.email = ""
        profile.displayName = "Orbitoa Friend"
        profile.hasCompletedOnboarding = false
        profile.currentStreakDays = 0

        try OrbitoaSeedStore.resetAllData(in: context)

        emailInput = ""
        passwordInput = ""
        displayNameInput = ""
        statusMessage = "Account and local data deleted."
    }

    private func formatDisplayName(from components: PersonNameComponents?) -> String? {
        guard let components else {
            return nil
        }
        let formatter = PersonNameComponentsFormatter()
        formatter.style = .default
        let formatted = formatter.string(from: components)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return formatted.isEmpty ? nil : formatted
    }

    private func resolvedDisplayName(
        preferred: String,
        fallbackEmail: String,
        existing: String
    ) -> String {
        let trimmedPreferred = preferred.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPreferred.isEmpty {
            return trimmedPreferred
        }
        let trimmedExisting = existing.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedExisting.isEmpty && trimmedExisting != "Orbitoa Friend" {
            return trimmedExisting
        }
        let prefix = fallbackEmail.split(separator: "@").first.map(String.init) ?? "Friend"
        guard let firstChar = prefix.first else {
            return "Orbitoa Friend"
        }
        return String(firstChar).uppercased() + prefix.dropFirst()
    }
}
