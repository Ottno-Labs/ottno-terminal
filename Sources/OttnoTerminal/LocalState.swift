import SwiftUI

/// View-local state, for builds that have no Xcode.
///
/// The macOS SDK declares `@State` as a macro implemented by a plugin that ships only with Xcode,
/// so a build with just the Command Line Tools cannot use it. This wrapper stores the value in
/// `State`, through its initializer, and so behaves the same.
@propertyWrapper
struct LocalState<Value>: DynamicProperty {
    private var storage: State<Value>

    init(wrappedValue: Value) {
        storage = State(initialValue: wrappedValue)
    }

    var wrappedValue: Value {
        get { storage.wrappedValue }
        nonmutating set { storage.wrappedValue = newValue }
    }

    var projectedValue: Binding<Value> { storage.projectedValue }
}
