///|
test "checks required names and types without requiring optional fields" {
  let schema = Schema::compile(
    @json.parse(
      (
        #|{"type":"object","required":["id","name"],"properties":{"id":{"type":"number"},"name":{"type":"string"},"active":{"type":"boolean"}}}
      ),
    ),
  )
  assert_eq(
    schema.validate(
      @json.parse(
        (
          #|{"id":1,"name":"林","extra":null}
        ),
      ),
    ),
    [],
  )
  assert_eq(
    schema.validate(
      @json.parse(
        (
          #|{"name":null,"active":"yes"}
        ),
      ),
    ),
    [
      MissingRequired(path="/id"),
      TypeMismatch(path="/name", expected="string", actual="null"),
      TypeMismatch(path="/active", expected="boolean", actual="string"),
    ],
  )
  assert_eq(schema.validate(@json.parse("[]")), [
    TypeMismatch(path="", expected="object", actual="array"),
  ])
}

///|
test "escapes JSON Pointer segments for nested fields" {
  let schema = Schema::compile(
    @json.parse(
      (
        #|{"type":"object","properties":{"a/b":{"type":"object","required":["~name"]}}}
      ),
    ),
  )
  assert_eq(
    schema.validate(
      @json.parse(
        (
          #|{"a/b":{}}
        ),
      ),
    ),
    [MissingRequired(path="/a~1b/~0name")],
  )
}

///|
test "rejects misspelled or unsupported constraints" {
  let schema_json = @json.parse(
    (
      #|{"type":"object","properties":{"name":{"type":"string","minLength":2}}}
    ),
  )
  let result = Ok(Schema::compile(schema_json)) catch { error => Err(error) }
  assert_true(
    result is Err(InvalidSchema(path="/properties/name/minLength", ..)),
  )
}

///|
test "rejects repeated required names" {
  let schema_json = @json.parse(
    (
      #|{"type":"object","required":["id","id"]}
    ),
  )
  let result = Ok(Schema::compile(schema_json)) catch { error => Err(error) }
  assert_true(result is Err(InvalidSchema(path="/required/1", ..)))
}

///|
test "validates array items with their index in the JSON Pointer" {
  let schema = Schema::compile(
    @json.parse(
      (
        #|{"type":"array","items":{"type":"object","required":["active"],"properties":{"active":{"type":"boolean"}}}}
      ),
    ),
  )
  let value = @json.parse(
    (
      #|[{"active":true},{},{"active":null},"empty"]
    ),
  )
  assert_eq(schema.validate(value), [
    MissingRequired(path="/1/active"),
    TypeMismatch(path="/2/active", expected="boolean", actual="null"),
    TypeMismatch(path="/3", expected="object", actual="string"),
  ])
  assert_eq(schema.validate(value, max_violations=1), [
    MissingRequired(path="/1/active"),
  ])
}

///|
test "integer constraints are exact even when doubles round or overflow" {
  let schema = Schema::compile(
    @json.parse(
      (
        #|{"type":"integer"}
      ),
    ),
  )
  let preserve_number_repr = true
  for
    token in [
      "1.0", "-0.000", "1200e-2", "0.01e2", "9007199254740993", "1e9999999999999999999",
      "0e-9999999999999999999",
    ] {
    let value = @json.parse(token, preserve_number_repr~)
    assert_eq(schema.validate(value), [])
  }
  for
    token in [
      "1e-9999999999999999999", "9007199254740993.5", "1200e-3", "0.01e1",
    ] {
    let value = @json.parse(token, preserve_number_repr~)
    assert_eq(schema.validate(value), [
      TypeMismatch(path="", expected="integer", actual="number"),
    ])
  }
  assert_eq(schema.validate(Json::number(42.0)), [])
  assert_eq(schema.validate(Json::number(0.5)), [
    TypeMismatch(path="", expected="integer", actual="number"),
  ])
}
