import TributariesKit
import TributariesUI

/// Every factory here, each under two names: its plain name, as in
/// tributaries-base-components, and with a `swift/` prefix, so that the control
/// plane can ask for this one by name (`swift/dots`) or for any (`dots`).
/// Each instance shows its view on `surfaces`: dots as an `.overlay`, the rest
/// as `.content`.
public func makeSwiftBaseSpecs(surfaces: any SurfaceHost) -> [FactorySpec] {
    let specs = [
        makeDotsSpec(surfaces: surfaces),
        makePlotSpec(surfaces: surfaces),
        makeTimeseriesSpec(surfaces: surfaces),
        makePieSpec(surfaces: surfaces),
    ]
    return specs.flatMap { spec in
        var prefixed = spec
        prefixed.name = "swift/" + spec.name
        return [spec, prefixed]
    }
}
