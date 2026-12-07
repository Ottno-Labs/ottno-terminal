## Summary

<!-- What changes for users or contributors, and why. Link the issue it addresses. -->

## Verification

- [ ] `swift build`
- [ ] `swift test`
- [ ] `swift format lint --recursive --strict Sources Tests Package.swift scripts/make-app-icon.swift`
- [ ] Manual checks, if any, are described above.

## Checklist

- [ ] Every commit is signed off (`git commit -s`) under the [DCO](https://developercertificate.org).
- [ ] The app still makes no network connections of its own (`scripts/check-no-network.sh`).
- [ ] Directly related documentation is updated.
- [ ] Third-party notices are current if dependencies or bundled assets changed.
