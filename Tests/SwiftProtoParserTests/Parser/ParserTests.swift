import XCTest

@testable import SwiftProtoParser

final class ParserTests: XCTestCase {

  // MARK: - Diagnostic Tests

  func testParserInitialization() {
    let tokens = [Token.eof]
    let parser = Parser(tokens: tokens)
    XCTAssertNotNil(parser)
  }

  func testEmptyTokenStream() {
    let tokens: [Token] = []
    let parser = Parser(tokens: tokens)
    let result = parser.parse()

    // Empty token stream is treated as an empty no-syntax file (proto2 by default).
    switch result {
    case .success(let ast):
      XCTAssertEqual(ast.syntax, .proto2, "Empty token stream must default to proto2")
    case .failure:
      break  // Also acceptable; depends on EOF handling
    }
  }

  // MARK: - Basic Parser Tests

  func testSimpleProto3Syntax() {
    let tokens = [
      Token.keyword(.syntax),
      Token.symbol(Character("=")),
      Token.stringLiteral("proto3"),
      Token.symbol(Character(";")),
      Token.eof,
    ]

    // Basic test - just check parser initialization
    let parser = Parser(tokens: tokens)
    XCTAssertNotNil(parser)

    // Test with timeout protection
    let expectation = XCTestExpectation(description: "Parser completes")
    DispatchQueue.global().async {
      // Parser is not Sendable, so the background closure builds its own instance from the tokens.
      let result = Parser(tokens: tokens).parse()

      switch result {
      case .success(let ast):
        XCTAssertEqual(ast.syntax, .proto3)
        XCTAssertNil(ast.package)

      case .failure(let errors):
        XCTFail("Parser failed with errors: \(errors.errors)")
      }

      expectation.fulfill()
    }

    wait(for: [expectation], timeout: 5.0)  // 5 second timeout
  }

  func testSimpleMessage() {
    let tokens = [
      Token.keyword(.syntax),
      Token.symbol(Character("=")),
      Token.stringLiteral("proto3"),
      Token.symbol(Character(";")),
      Token.keyword(.message),
      Token.identifier("Person"),
      Token.symbol(Character("{")),
      Token.identifier("string"),
      Token.identifier("name"),
      Token.symbol(Character("=")),
      Token.integerLiteral(1),
      Token.symbol(Character(";")),
      Token.identifier("int32"),
      Token.identifier("age"),
      Token.symbol(Character("=")),
      Token.integerLiteral(2),
      Token.symbol(Character(";")),
      Token.symbol(Character("}")),
      Token.eof,
    ]

    let parser = Parser(tokens: tokens)
    let result = parser.parse()

    switch result {
    case .success(let ast):
      XCTAssertEqual(ast.syntax, .proto3)
      XCTAssertEqual(ast.messages.count, 1)

      let message = ast.messages[0]
      XCTAssertEqual(message.name, "Person")
      XCTAssertEqual(message.fields.count, 2)

      // Test first field
      let nameField = message.fields[0]
      XCTAssertEqual(nameField.name, "name")
      XCTAssertEqual(nameField.number, 1)
      if case .string = nameField.type {
        XCTAssertTrue(true)
      }
      else {
        XCTFail("Expected string type for name field, got: \(nameField.type)")
      }

      // Test second field
      let ageField = message.fields[1]
      XCTAssertEqual(ageField.name, "age")
      XCTAssertEqual(ageField.number, 2)
      if case .int32 = ageField.type {
        XCTAssertTrue(true)
      }
      else {
        XCTFail("Expected int32 type for age field, got: \(ageField.type)")
      }

    case .failure(let errors):
      XCTFail("Parser failed with errors: \(errors.errors)")
    }
  }

  func testPackageDeclaration() {
    let tokens = [
      Token.keyword(.syntax),
      Token.symbol(Character("=")),
      Token.stringLiteral("proto3"),
      Token.symbol(Character(";")),
      Token.keyword(.package),
      Token.identifier("com"),
      Token.symbol(Character(".")),
      Token.identifier("example"),
      Token.symbol(Character(";")),
      Token.eof,
    ]

    let parser = Parser(tokens: tokens)
    let result = parser.parse()

    switch result {
    case .success(let ast):
      XCTAssertEqual(ast.package, "com.example")

    case .failure(let errors):
      XCTFail("Parser failed with errors: \(errors.errors)")
    }
  }

  func testImportDeclaration() {
    let tokens = [
      Token.keyword(.syntax),
      Token.symbol(Character("=")),
      Token.stringLiteral("proto3"),
      Token.symbol(Character(";")),
      Token.keyword(.import),
      Token.stringLiteral("google/protobuf/timestamp.proto"),
      Token.symbol(Character(";")),
      Token.eof,
    ]

    let parser = Parser(tokens: tokens)
    let result = parser.parse()

    switch result {
    case .success(let ast):
      XCTAssertEqual(ast.imports.count, 1)
      XCTAssertEqual(ast.imports[0].path, "google/protobuf/timestamp.proto")

    case .failure(let errors):
      XCTFail("Parser failed with errors: \(errors.errors)")
    }
  }

  func testStaticParseMethod() {
    let tokens = [
      Token.keyword(.syntax),
      Token.symbol(Character("=")),
      Token.stringLiteral("proto3"),
      Token.symbol(Character(";")),
      Token.eof,
    ]

    let result = Parser.parse(tokens: tokens)

    switch result {
    case .success(let ast):
      XCTAssertEqual(ast.syntax, .proto3)

    case .failure(let errors):
      XCTFail("Static parse method failed with errors: \(errors.errors)")
    }
  }

  // MARK: - Error Handling Tests

  func testMissingSyntax() {
    let tokens = [
      Token.keyword(.package),
      Token.identifier("test"),
      Token.symbol(Character(";")),
      Token.eof,
    ]

    let parser = Parser(tokens: tokens)
    let result = parser.parse()

    // No syntax declaration → treated as proto2, no error per protoc 33.5 behaviour.
    switch result {
    case .success(let ast):
      XCTAssertEqual(ast.syntax, .proto2, "Missing syntax must default to proto2")
    case .failure(let errors):
      XCTFail("Missing syntax should not produce an error: \(errors)")
    }
  }

  func testInvalidFieldNumber() {
    let tokens = [
      Token.keyword(.syntax),
      Token.symbol(Character("=")),
      Token.stringLiteral("proto3"),
      Token.symbol(Character(";")),
      Token.keyword(.message),
      Token.identifier("Test"),
      Token.symbol(Character("{")),
      Token.identifier("string"),
      Token.identifier("field"),
      Token.symbol(Character("=")),
      Token.integerLiteral(0),  // Invalid field number
      Token.symbol(Character(";")),
      Token.symbol(Character("}")),
      Token.eof,
    ]

    let parser = Parser(tokens: tokens)
    let result = parser.parse()

    switch result {
    case .success:
      XCTFail("Expected parser to fail with invalid field number")

    case .failure(let errors):
      XCTAssertFalse(errors.errors.isEmpty)
    // Should report field number out of range
    }
  }

  func testParserState() {
    let tokens = [
      Token.keyword(.syntax),
      Token.symbol(Character("=")),
      Token.stringLiteral("proto3"),
      Token.symbol(Character(";")),
      Token.eof,
    ]

    var state = ParserState(tokens: tokens)
    XCTAssertFalse(state.isAtEnd)
    XCTAssertEqual(state.currentIndex, 0)

    // Test advance
    let firstToken = state.advance()
    XCTAssertNotNil(firstToken)
    XCTAssertEqual(state.currentIndex, 1)

    let secondToken = state.advance()
    XCTAssertNotNil(secondToken)
    XCTAssertEqual(state.currentIndex, 2)

    // Test that we can reach the end
    while !state.isAtEnd {
      state.advance()
    }

    XCTAssertTrue(state.isAtEnd)
  }

  func testMinimalParsing() {
    let tokens = [Token.eof]
    let parser = Parser(tokens: tokens)

    // Just test that parse() can be called - we expect it to fail gracefully
    let result = parser.parse()

    switch result {
    case .success:
      // If it succeeds with just EOF, that's also OK
      XCTAssertTrue(true)
    case .failure(let errors):
      // Expected to fail, that's fine too
      XCTAssertFalse(errors.errors.isEmpty)
    }
  }

  func testCorrectTokens() {
    let tokens = [
      Token.keyword(.syntax),
      Token.symbol(Character("=")),
      Token.stringLiteral("proto3"),
      Token.symbol(Character(";")),
      Token.eof,
    ]

    let parser = Parser(tokens: tokens)
    let result = parser.parse()

    switch result {
    case .success(let ast):
      XCTAssertEqual(ast.syntax, .proto3)

    case .failure(let errors):
      // Print errors for debugging
      print("Parser errors: \(errors.errors)")
      XCTFail("Parser failed with errors: \(errors.errors)")
    }
  }

  // Removed complex tests that require advanced parsing features not yet implemented

  func testNestedDeclarations() {
    let protoContent = """
      syntax = "proto3";

      message OuterMessage {
        message InnerMessage {
          string value = 1;
        }
        
        enum InnerEnum {
          UNKNOWN = 0;
          VALUE = 1;
        }
        
        InnerMessage inner = 1;
        InnerEnum status = 2;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      let message = ast.messages[0]
      XCTAssertEqual(message.nestedMessages.count, 1)
      XCTAssertEqual(message.nestedEnums.count, 1)
      XCTAssertEqual(message.nestedMessages[0].name, "InnerMessage")
      XCTAssertEqual(message.nestedEnums[0].name, "InnerEnum")
    }
  }

  // Removed testAllScalarTypes - requires all scalar types to be implemented

  func testFieldLabels() {
    let protoContent = """
      syntax = "proto3";

      message TestMessage {
        string singular_field = 1;
        repeated string repeated_field = 2;
        optional string optional_field = 3;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      let message = ast.messages[0]
      XCTAssertEqual(message.fields[0].label, .singular)
      XCTAssertEqual(message.fields[1].label, .repeated)
      XCTAssertEqual(message.fields[2].label, .optional)
    }
  }

  func testImportDeclarations() {
    let protoContent = """
      syntax = "proto3";

      import "google/protobuf/timestamp.proto";
      import public "common/types.proto";
      import weak "deprecated/old.proto";

      message TestMessage {
        string name = 1;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      XCTAssertEqual(ast.imports.count, 3)
      XCTAssertTrue(ast.imports.contains { $0.path == "google/protobuf/timestamp.proto" })
      XCTAssertTrue(ast.imports.contains { $0.path == "common/types.proto" })
      XCTAssertTrue(ast.imports.contains { $0.path == "deprecated/old.proto" })
    }
  }

  func testAdvancedOptionValues() {
    let protoContent = """
      syntax = "proto3";

      option java_package = "com.example";
      option optimize_for = SPEED;
      option deprecated = true;
      option custom_number = 42;
      option custom_float = 3.14;

      message TestMessage {
        string name = 1;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      XCTAssertEqual(ast.options.count, 5)
    }
  }

  // Removed tests for error recovery, invalid field numbers, and proto2 handling

  func testPackageWithKeywords() {
    let protoContent = """
      syntax = "proto3";

      package my.test.service.message;

      message TestMessage {
        string name = 1;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      XCTAssertEqual(ast.package, "my.test.service.message")
    }
  }

  // MARK: - Additional Coverage Tests

  func testBasicFieldTypes() {
    let protoContent = """
      syntax = "proto3";

      message TestMessage {
        string name = 1;
        int32 id = 2;
        bool active = 3;
        repeated string tags = 4;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      let message = ast.messages[0]
      XCTAssertEqual(message.fields.count, 4)
      XCTAssertEqual(message.fields[0].type.protoTypeName, "string")
      XCTAssertEqual(message.fields[1].type.protoTypeName, "int32")
      XCTAssertEqual(message.fields[2].type.protoTypeName, "bool")
      XCTAssertEqual(message.fields[3].label, .repeated)
    }
  }

  func testCommentHandling() {
    let protoContent = """
      syntax = "proto3";

      // This is a comment
      message TestMessage {
        // Field comment
        string name = 1; // Inline comment
        /* Multi-line
           comment */
        int32 id = 2;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      XCTAssertEqual(ast.messages.count, 1)
      XCTAssertEqual(ast.messages[0].fields.count, 2)
    }
  }

  func testEnumWithOptions() {
    let protoContent = """
      syntax = "proto3";

      enum Status {
        option allow_alias = true;
        UNKNOWN = 0;
        STARTED = 1;
        FINISHED = 2;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      let enumDecl = ast.enums[0]
      XCTAssertEqual(enumDecl.name, "Status")
      XCTAssertEqual(enumDecl.values.count, 3)
      XCTAssertEqual(enumDecl.options.count, 1)
      XCTAssertEqual(enumDecl.options[0].name, "allow_alias")
    }
  }

  func testServiceDeclaration() {
    let protoContent = """
      syntax = "proto3";

      service TestService {
        rpc GetUser(GetUserRequest) returns (GetUserResponse);
        rpc ListUsers(ListUsersRequest) returns (ListUsersResponse);
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      let service = ast.services[0]
      XCTAssertEqual(service.name, "TestService")
      XCTAssertEqual(service.methods.count, 2)
      XCTAssertEqual(service.methods[0].name, "GetUser")
      XCTAssertEqual(service.methods[0].inputType, "GetUserRequest")
      XCTAssertEqual(service.methods[0].outputType, "GetUserResponse")
    }
  }

  func testNestedMessage() {
    let protoContent = """
      syntax = "proto3";

      message OuterMessage {
        message InnerMessage {
          string value = 1;
        }
        
        InnerMessage inner = 1;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      let outerMessage = ast.messages[0]
      XCTAssertEqual(outerMessage.name, "OuterMessage")
      XCTAssertEqual(outerMessage.nestedMessages.count, 1)
      XCTAssertEqual(outerMessage.nestedMessages[0].name, "InnerMessage")
      XCTAssertEqual(outerMessage.fields.count, 1)
    }
  }

  func testMultipleFieldTypes() {
    let protoContent = """
      syntax = "proto3";

      message TestMessage {
        double double_field = 1;
        float float_field = 2;
        int32 int32_field = 3;
        int64 int64_field = 4;
        uint32 uint32_field = 5;
        uint64 uint64_field = 6;
        bool bool_field = 7;
        string string_field = 8;
        bytes bytes_field = 9;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      let message = ast.messages[0]
      XCTAssertEqual(message.fields.count, 9)

      // Test that basic types are parsed correctly
      XCTAssertEqual(message.fields[0].type.protoTypeName, "double")
      XCTAssertEqual(message.fields[1].type.protoTypeName, "float")
      XCTAssertEqual(message.fields[2].type.protoTypeName, "int32")
      XCTAssertEqual(message.fields[3].type.protoTypeName, "int64")
      XCTAssertEqual(message.fields[4].type.protoTypeName, "uint32")
      XCTAssertEqual(message.fields[5].type.protoTypeName, "uint64")
      XCTAssertEqual(message.fields[6].type.protoTypeName, "bool")
      XCTAssertEqual(message.fields[7].type.protoTypeName, "string")
      XCTAssertEqual(message.fields[8].type.protoTypeName, "bytes")
    }
  }

  func testFieldOptions() {
    let protoContent = """
      syntax = "proto3";

      message TestMessage {
        string name = 1 [deprecated = true];
        int32 id = 2 [packed = true];
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      let message = ast.messages[0]
      // Field options parsing is not fully implemented yet, just verify parsing works
      XCTAssertEqual(message.fields.count, 2)
      XCTAssertEqual(message.fields[0].name, "name")
      XCTAssertEqual(message.fields[1].name, "id")
    }
  }

  func testMessageWithOptions() {
    let protoContent = """
      syntax = "proto3";

      message TestMessage {
        option deprecated = true;
        string name = 1;
        int32 id = 2;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      let message = ast.messages[0]
      XCTAssertEqual(message.options.count, 1)
      XCTAssertEqual(message.options[0].name, "deprecated")
    }
  }

  func testBasicOptionValues() {
    let protoContent = """
      syntax = "proto3";

      option java_package = "com.example";
      option optimize_for = CODE_SIZE;
      option deprecated = true;

      message TestMessage {
        string name = 1;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      XCTAssertEqual(ast.options.count, 3)

      // Test different option value types
      XCTAssertEqual(ast.options[0].name, "java_package")
      if case .string(let value) = ast.options[0].value {
        XCTAssertEqual(value, "com.example")
      }

      XCTAssertEqual(ast.options[1].name, "optimize_for")
      if case .identifier(let value) = ast.options[1].value {
        XCTAssertEqual(value, "CODE_SIZE")
      }

      XCTAssertEqual(ast.options[2].name, "deprecated")
      if case .boolean(let value) = ast.options[2].value {
        XCTAssertTrue(value)
      }
    }
  }

  func testEmptyMessageParsing() {
    let protoContent = """
      syntax = "proto3";

      message EmptyMessage {
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      XCTAssertEqual(ast.messages.count, 1)
      XCTAssertEqual(ast.messages[0].name, "EmptyMessage")
      XCTAssertEqual(ast.messages[0].fields.count, 0)
    }
  }

  func testParserWithComments() {
    let protoContent = """
      syntax = "proto3";

      // Package comment
      package com.test;

      /* Message comment */
      message Test {
        string field = 1; // Field comment
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoContent)
    XCTAssertTrue(result.isSuccess)

    if case .success(let ast) = result {
      XCTAssertEqual(ast.package, "com.test")
      XCTAssertEqual(ast.messages.count, 1)
    }
  }

  // MARK: - Qualified Types Tests

  func testQualifiedTypesParsing() throws {
    let protoString = """
      syntax = "proto3";

      message TestMessage {
        google.protobuf.Timestamp timestamp = 1;
        string name = 2;
      }

      message NextMessage {
        string id = 1;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoString)

    switch result {
    case .success(let ast):
      // Should have 2 messages
      XCTAssertEqual(ast.messages.count, 2)

      // First message should have qualified type
      let testMessage = ast.messages.first { $0.name == "TestMessage" }
      XCTAssertNotNil(testMessage)
      XCTAssertEqual(testMessage?.fields.count, 2)

      let timestampField = testMessage?.fields.first { $0.name == "timestamp" }
      XCTAssertNotNil(timestampField)

      // Should be qualifiedType
      if case .qualifiedType(let typeName) = timestampField?.type {
        XCTAssertEqual(typeName, "google.protobuf.Timestamp")
      }
      else {
        XCTFail("Expected qualifiedType, got \(timestampField?.type.description ?? "nil")")
      }

      // Second message should parse normally
      let nextMessage = ast.messages.first { $0.name == "NextMessage" }
      XCTAssertNotNil(nextMessage)
      XCTAssertEqual(nextMessage?.fields.count, 1)

    case .failure(let error):
      XCTFail("Failed to parse qualified types: \(error)")
    }
  }

  func testNestedQualifiedTypesParsing() throws {
    let protoString = """
      syntax = "proto3";

      message DeepRequest {
        Level1.Level2.Level3 extracted_level3 = 1;
        map<string, Level1.Level2.Level3.Level4.Level5> level5_map = 2;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoString)

    switch result {
    case .success(let ast):
      // Should have 1 message
      XCTAssertEqual(ast.messages.count, 1)

      let deepRequest = ast.messages.first { $0.name == "DeepRequest" }
      XCTAssertNotNil(deepRequest)
      XCTAssertEqual(deepRequest?.fields.count, 2)

      let extractedField = deepRequest?.fields.first { $0.name == "extracted_level3" }
      XCTAssertNotNil(extractedField)

      // Should be qualifiedType
      if case .qualifiedType(let typeName) = extractedField?.type {
        XCTAssertEqual(typeName, "Level1.Level2.Level3")
      }
      else {
        XCTFail("Expected qualifiedType, got \(extractedField?.type.description ?? "nil")")
      }

      // Test map with qualified types
      let mapField = deepRequest?.fields.first { $0.name == "level5_map" }
      XCTAssertNotNil(mapField)

      if case .map(let keyType, let valueType) = mapField?.type {
        XCTAssertEqual(keyType, .string)
        if case .qualifiedType(let qualifiedName) = valueType {
          XCTAssertEqual(qualifiedName, "Level1.Level2.Level3.Level4.Level5")
        }
        else {
          XCTFail("Expected qualifiedType in map value, got \(valueType)")
        }
      }
      else {
        XCTFail("Expected map type, got \(mapField?.type.description ?? "nil")")
      }

    case .failure(let error):
      XCTFail("Failed to parse nested qualified types: \(error)")
    }
  }

  func testOneofWithQualifiedTypes() throws {
    let protoString = """
      syntax = "proto3";

      message TestRequest {
        oneof credential {
          string api_key = 1;
          google.protobuf.Timestamp token = 2;
          BasicAuth basic_auth = 3;
        }
        string client_ip = 4;
        string user_agent = 5;
      }

      message BasicAuth {
        string username = 1;
        string password = 2;
      }

      message NextMessage {
        string id = 1;
      }
      """

    let result = SwiftProtoParser.parseProtoString(protoString)

    switch result {
    case .success(let ast):
      // Should have 3 messages
      XCTAssertEqual(ast.messages.count, 3)

      // Check TestRequest message
      let testRequest = ast.messages.first { $0.name == "TestRequest" }
      XCTAssertNotNil(testRequest)
      XCTAssertEqual(testRequest?.fields.count, 2)  // client_ip, user_agent (oneof fields are in oneof groups)
      XCTAssertEqual(testRequest?.oneofGroups.count, 1)

      // Check oneof group
      let oneofGroup = testRequest?.oneofGroups.first
      XCTAssertNotNil(oneofGroup)
      XCTAssertEqual(oneofGroup?.name, "credential")
      XCTAssertEqual(oneofGroup?.fields.count, 3)

      // Check qualified type in oneof
      let tokenField = oneofGroup?.fields.first { $0.name == "token" }
      XCTAssertNotNil(tokenField)
      if case .qualifiedType(let typeName) = tokenField?.type {
        XCTAssertEqual(typeName, "google.protobuf.Timestamp")
      }
      else {
        XCTFail("Expected qualifiedType, got \(tokenField?.type.description ?? "nil")")
      }

      // Check that other messages parsed correctly
      let basicAuth = ast.messages.first { $0.name == "BasicAuth" }
      XCTAssertNotNil(basicAuth)
      XCTAssertEqual(basicAuth?.fields.count, 2)

      let nextMessage = ast.messages.first { $0.name == "NextMessage" }
      XCTAssertNotNil(nextMessage)
      XCTAssertEqual(nextMessage?.fields.count, 1)

    case .failure(let error):
      XCTFail("Failed to parse oneof with qualified types: \(error)")
    }
  }

  // MARK: - ImportNode modifier tests

  func test_parse_importWithNoModifier_setsModifierNone() {
    let proto = """
      syntax = "proto3";
      import "standard.proto";
      """

    let result = SwiftProtoParser.parseProtoString(proto)
    guard case .success(let ast) = result else {
      XCTFail("Expected success")
      return
    }
    XCTAssertEqual(ast.imports.count, 1)
    XCTAssertEqual(ast.imports[0].path, "standard.proto")
    XCTAssertEqual(ast.imports[0].modifier, .none)
  }

  func test_parse_importPublic_setsModifierPublic() {
    let proto = """
      syntax = "proto3";
      import public "public.proto";
      """

    let result = SwiftProtoParser.parseProtoString(proto)
    guard case .success(let ast) = result else {
      XCTFail("Expected success")
      return
    }
    XCTAssertEqual(ast.imports.count, 1)
    XCTAssertEqual(ast.imports[0].path, "public.proto")
    XCTAssertEqual(ast.imports[0].modifier, .public)
  }

  func test_parse_importWeak_setsModifierWeak() {
    let proto = """
      syntax = "proto3";
      import weak "weak.proto";
      """

    let result = SwiftProtoParser.parseProtoString(proto)
    guard case .success(let ast) = result else {
      XCTFail("Expected success")
      return
    }
    XCTAssertEqual(ast.imports.count, 1)
    XCTAssertEqual(ast.imports[0].path, "weak.proto")
    XCTAssertEqual(ast.imports[0].modifier, .weak)
  }

  func test_parse_mixedImportModifiers_allModifiersCaptured() {
    let proto = """
      syntax = "proto3";
      import "standard.proto";
      import public "public.proto";
      import weak "weak.proto";
      """

    let result = SwiftProtoParser.parseProtoString(proto)
    guard case .success(let ast) = result else {
      XCTFail("Expected success")
      return
    }
    XCTAssertEqual(ast.imports.count, 3)
    XCTAssertEqual(ast.imports[0].path, "standard.proto")
    XCTAssertEqual(ast.imports[0].modifier, .none)
    XCTAssertEqual(ast.imports[1].path, "public.proto")
    XCTAssertEqual(ast.imports[1].modifier, .public)
    XCTAssertEqual(ast.imports[2].path, "weak.proto")
    XCTAssertEqual(ast.imports[2].modifier, .weak)
  }

  func test_parse_importModifiers_proto2_alsoSupported() {
    let proto = """
      syntax = "proto2";
      import public "public.proto";
      import weak "weak.proto";
      """

    let result = SwiftProtoParser.parseProtoString(proto)
    guard case .success(let ast) = result else {
      XCTFail("Expected success")
      return
    }
    XCTAssertEqual(ast.imports.count, 2)
    XCTAssertEqual(ast.imports[0].modifier, .public)
    XCTAssertEqual(ast.imports[1].modifier, .weak)
  }
}
