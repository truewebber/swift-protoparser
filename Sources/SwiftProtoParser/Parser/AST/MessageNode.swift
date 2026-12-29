import Foundation

// MARK: - ReservedNumberRange

/// A closed range of reserved field/enum-value numbers as written in a `.proto` file.
///
/// Examples:
/// - `reserved 5;` → `ReservedNumberRange(start: 5, end: 5)`
/// - `reserved 1 to 10;` → `ReservedNumberRange(start: 1, end: 10)`
/// - `reserved 1 to max;` → `ReservedNumberRange(start: 1, end: ReservedNumberRange.maxSentinel)`
struct ReservedNumberRange: Equatable, Sendable {
  /// Sentinel value stored in `end` when the `max` keyword is used.
  /// Chosen so that descriptor builders can handle message and enum cases correctly:
  /// - Message descriptor (exclusive end): `end = 536_870_912`
  /// - Enum descriptor (inclusive end): `end = Int32.max = 2_147_483_647`
  static let maxSentinel: Int32 = Int32.max

  let start: Int32
  /// Inclusive end value; `Int32.max` means the `max` keyword was written.
  let end: Int32

  /// `true` when the `max` keyword was used as the range end.
  var endIsMax: Bool { end == Self.maxSentinel }

  /// Convenience initialiser for a single reserved number (`reserved N`).
  init(_ value: Int32) {
    start = value
    end = value
  }

  init(start: Int32, end: Int32) {
    self.start = start
    self.end = end
  }
}

// MARK: - ExtensionRangeNode

/// A single `declaration = { ... }` entry inside an extension range options block.
///
/// Corresponds to `ExtensionRangeOptions.Declaration` in descriptor.proto.
struct ExtensionRangeDeclarationNode: Equatable, Sendable {
  /// The extension field number this declaration applies to.
  let number: Int32?
  /// The fully-qualified name of the extension field (e.g. `.foo.bar_ext`).
  let fullName: String?
  /// The fully-qualified type name of the extension field (e.g. `.foo.Bar`).
  let typeName: String?
  /// Whether this extension field is reserved and must not be used.
  let reserved: Bool?
  /// Whether this extension field is repeated.
  let repeated: Bool?
}

/// The options block attached to an extension range declaration.
///
/// Corresponds to `ExtensionRangeOptions` in descriptor.proto.
/// Parsed from the `[declaration = { ... }, verification = STATE]` syntax.
struct ExtensionRangeOptionsNode: Equatable, Sendable {
  /// Zero or more `declaration = { ... }` entries.
  let declarations: [ExtensionRangeDeclarationNode]
  /// The verification state: `"DECLARATION"` or `"UNVERIFIED"`.
  let verification: String?
}

/// Represents a single extension range declaration inside a proto2 message.
///
/// Extension ranges allow external `.proto` files to add fields to a message
/// using the `extend` keyword. The `end` value is stored **exclusive** (as
/// required by the protobuf descriptor format), i.e. the parsed `M` in
/// `extensions N to M` is stored as `M + 1`, and `max` maps to `536870912`.
struct ExtensionRangeNode: Equatable, Sendable {
  /// The first field number in the range (inclusive).
  let start: Int32
  /// One past the last field number in the range (exclusive), matching the descriptor format.
  let end: Int32
  /// Optional options block attached to this range (e.g. `declaration = { ... }`).
  let options: ExtensionRangeOptionsNode?

  init(start: Int32, end: Int32, options: ExtensionRangeOptionsNode? = nil) {
    self.start = start
    self.end = end
    self.options = options
  }
}

// MARK: - MessageNode

/// Represents a protobuf message definition.
struct MessageNode: Equatable, Sendable {
  /// The message name.
  let name: String

  /// The message fields.
  let fields: [FieldNode]

  /// Nested message definitions.
  let nestedMessages: [MessageNode]

  /// Nested enum definitions.
  let nestedEnums: [EnumNode]

  /// Oneof groups.
  let oneofGroups: [OneofNode]

  /// Message-specific options.
  let options: [OptionNode]

  /// Reserved field numbers (stored as closed ranges) and names.
  let reservedRanges: [ReservedNumberRange]
  let reservedNames: [String]

  /// Backward-compatible expansion of reserved ranges into individual numbers.
  ///
  /// Avoids expanding `max` ranges; callers that only need individual numbers
  /// for small ranges should prefer this over directly iterating `reservedRanges`.
  var reservedNumbers: [Int32] {
    reservedRanges.flatMap { r -> [Int32] in
      guard !r.endIsMax else { return [r.start] }
      return Array(r.start...r.end)
    }
  }

  /// Extension ranges declared inside this message (proto2 only).
  let extensionRanges: [ExtensionRangeNode]

  /// Extend blocks declared inside this message body (nested extends).
  ///
  /// Fields from these extend blocks go into `DescriptorProto.extension` of this message,
  /// not into `FileDescriptorProto.extension`.
  let nestedExtends: [ExtendNode]

  /// Group field declarations inside this message (proto2 only).
  ///
  /// Each `GroupFieldNode` carries both the field descriptor (label, number) and the
  /// inline nested message body. The DescriptorBuilder is responsible for expanding
  /// these into a regular field + synthetic nested message.
  let groupFields: [GroupFieldNode]

  init(
    name: String,
    fields: [FieldNode] = [],
    nestedMessages: [MessageNode] = [],
    nestedEnums: [EnumNode] = [],
    oneofGroups: [OneofNode] = [],
    options: [OptionNode] = [],
    reservedRanges: [ReservedNumberRange] = [],
    reservedNames: [String] = [],
    extensionRanges: [ExtensionRangeNode] = [],
    nestedExtends: [ExtendNode] = [],
    groupFields: [GroupFieldNode] = []
  ) {
    self.name = name
    self.fields = fields
    self.nestedMessages = nestedMessages
    self.nestedEnums = nestedEnums
    self.oneofGroups = oneofGroups
    self.options = options
    self.reservedRanges = reservedRanges
    self.reservedNames = reservedNames
    self.extensionRanges = extensionRanges
    self.nestedExtends = nestedExtends
    self.groupFields = groupFields
  }

  /// Returns all field numbers used in this message (including oneof and group fields).
  var usedFieldNumbers: Set<Int32> {
    var numbers = Set(fields.map { $0.number })

    for oneof in oneofGroups {
      numbers.formUnion(Set(oneof.fields.map { $0.number }))
    }

    for group in groupFields {
      numbers.insert(group.fieldNumber)
    }

    return numbers
  }

  /// Returns all field names used in this message (including oneof and group fields).
  var usedFieldNames: Set<String> {
    var names = Set(fields.map { $0.name })

    for oneof in oneofGroups {
      names.formUnion(Set(oneof.fields.map { $0.name }))
    }

    for group in groupFields {
      names.insert(group.groupName.lowercased())
    }

    return names
  }

  /// Returns the field with the given name, if it exists.
  func field(named name: String) -> FieldNode? {
    // Check regular fields
    if let field = fields.first(where: { $0.name == name }) {
      return field
    }

    // Check oneof fields
    for oneof in oneofGroups {
      if let field = oneof.fields.first(where: { $0.name == name }) {
        return field
      }
    }

    return nil
  }

  /// Returns the field with the given number, if it exists.
  func field(withNumber number: Int32) -> FieldNode? {
    // Check regular fields
    if let field = fields.first(where: { $0.number == number }) {
      return field
    }

    // Check oneof fields
    for oneof in oneofGroups {
      if let field = oneof.fields.first(where: { $0.number == number }) {
        return field
      }
    }

    return nil
  }
}

/// Represents a oneof group within a protobuf message.
struct OneofNode: Equatable, Sendable {
  /// The oneof group name.
  let name: String

  /// The fields within this oneof group.
  let fields: [FieldNode]

  /// Oneof-specific options.
  let options: [OptionNode]

  init(
    name: String,
    fields: [FieldNode] = [],
    options: [OptionNode] = []
  ) {
    self.name = name
    self.fields = fields
    self.options = options
  }
}

// MARK: - CustomStringConvertible
extension MessageNode: CustomStringConvertible {
  var description: String {
    var lines: [String] = []

    lines.append("message \(name) {")

    // Add options
    for option in options {
      lines.append("  \(option.description)")
    }

    // Add reserved numbers
    if !reservedNumbers.isEmpty {
      lines.append("  reserved \(reservedNumbers.map(String.init).joined(separator: ", "));")
    }

    // Add reserved names
    if !reservedNames.isEmpty {
      let quotedNames = reservedNames.map { "\"\($0)\"" }
      lines.append("  reserved \(quotedNames.joined(separator: ", "));")
    }

    // Add nested enums
    for nestedEnum in nestedEnums {
      let enumLines = nestedEnum.description.split(separator: "\n")
      for line in enumLines {
        lines.append("  \(line)")
      }
      lines.append("")
    }

    // Add nested messages
    for nestedMessage in nestedMessages {
      let messageLines = nestedMessage.description.split(separator: "\n")
      for line in messageLines {
        lines.append("  \(line)")
      }
      lines.append("")
    }

    // Add oneof groups
    for oneof in oneofGroups {
      let oneofLines = oneof.description.split(separator: "\n")
      for line in oneofLines {
        lines.append("  \(line)")
      }
      lines.append("")
    }

    // Add fields
    for field in fields {
      lines.append("  \(field.description)")
    }

    lines.append("}")

    return lines.joined(separator: "\n")
  }
}

// MARK: - CustomStringConvertible
extension OneofNode: CustomStringConvertible {
  var description: String {
    var lines: [String] = []

    lines.append("oneof \(name) {")

    // Add options
    for option in options {
      lines.append("  \(option.description)")
    }

    // Add fields
    for field in fields {
      lines.append("  \(field.description)")
    }

    lines.append("}")

    return lines.joined(separator: "\n")
  }
}
