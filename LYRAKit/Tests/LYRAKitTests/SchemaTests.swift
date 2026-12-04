import Foundation
import FoundationModels
import Testing
@testable import LYRAKit

/// No model call: inspects the guided-generation schema only.
struct SchemaTests {
    @Test func printSchema() throws {
        let schema = GeneratedPlan.generationSchema
        print("SCHEMA: \(schema)")
        let data = try JSONEncoder().encode(schema)
        print("SCHEMA_JSON: \(String(decoding: data, as: UTF8.self))")
    }
}
