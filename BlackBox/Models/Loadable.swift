import Foundation

enum Loadable<Value> {
    case idle
    case loading
    case loaded(Value)
    case failed(String)
}

extension Loadable: Equatable where Value: Equatable {}
