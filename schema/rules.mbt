///|
pub suberror SchemaError {
  InvalidSchema(path~ : String, reason~ : String)
}

///|
pub fn SchemaError::describe(self : SchemaError) -> String {
  match self {
    InvalidSchema(path~, reason~) =>
      if path == "" {
        reason
      } else {
        "\{path}: \{reason}"
      }
  }
}

///|
#derive(Eq, Debug)
pub enum Violation {
  MissingRequired(path~ : String)
  TypeMismatch(path~ : String, expected~ : String, actual~ : String)
}

///|
#derive(Eq)
priv enum ValueKind {
  NullKind
  BooleanKind
  NumberKind
  IntegerKind
  StringKind
  ArrayKind
  ObjectKind
}

///|
fn ValueKind::name(self : ValueKind) -> String {
  match self {
    NullKind => "null"
    BooleanKind => "boolean"
    NumberKind => "number"
    IntegerKind => "integer"
    StringKind => "string"
    ArrayKind => "array"
    ObjectKind => "object"
  }
}

///|
fn kind_of(value : Json) -> ValueKind {
  match value {
    Null => NullKind
    True | False => BooleanKind
    Number(_, ..) => NumberKind
    String(_) => StringKind
    Array(_) => ArrayKind
    Object(_) => ObjectKind
  }
}

///|
priv enum Rule {
  Typed(ValueKind)
  ObjectRule(required~ : Array[String], properties~ : Array[(String, Rule)])
  ArrayRule(Rule)
}

///|
pub struct Schema {
  priv root : Rule
}

///|
fn child_path(path : String, key : String) -> String {
  path + "/" + key.replace_all(old="~", new="~0").replace_all(old="/", new="~1")
}

///|
fn parse_type(value : Json, path : String) -> ValueKind raise SchemaError {
  match value {
    String("null") => NullKind
    String("boolean") => BooleanKind
    String("number") => NumberKind
    String("integer") => IntegerKind
    String("string") => StringKind
    String("array") => ArrayKind
    String("object") => ObjectKind
    _ => raise InvalidSchema(path~, reason="expected a supported type name")
  }
}

///|
fn parse_required(
  value : Json,
  path : String,
) -> Array[String] raise SchemaError {
  guard value is Array(names) else {
    raise InvalidSchema(
      path~,
      reason="required must be an array of unique strings",
    )
  }
  let seen = Map([])
  let required = []
  for index, value in names {
    guard value is String(name) && !seen.contains(name) else {
      raise InvalidSchema(
        path=child_path(path, index.to_string()),
        reason="required must contain unique strings",
      )
    }
    seen[name] = true
    required.push(name)
  }
  required
}

///|
fn compile_rule(
  value : Json,
  path : String,
  depth : Int32,
) -> Rule raise SchemaError {
  guard depth <= 64 else {
    raise InvalidSchema(path~, reason="schema nesting exceeds 64 levels")
  }
  guard value is Object(fields) else {
    raise InvalidSchema(path~, reason="expected a schema object")
  }
  let type_path = child_path(path, "type")
  guard fields.get("type") is Some(type_value) else {
    raise InvalidSchema(path=type_path, reason="type is required")
  }
  let kind = parse_type(type_value, type_path)
  let mut required = []
  let properties = []
  let mut items = None
  for key, entry in fields {
    let keyword_path = child_path(path, key)
    match key {
      "type" => ()
      "$schema" if depth == 0 =>
        if !(entry is String("https://json-schema.org/draft/2020-12/schema")) {
          raise InvalidSchema(
            path=keyword_path,
            reason="expected the Draft 2020-12 schema URI",
          )
        }
      "required" if kind == ObjectKind =>
        required = parse_required(entry, keyword_path)
      "properties" if kind == ObjectKind => {
        guard entry is Object(fields) else {
          raise InvalidSchema(
            path=keyword_path,
            reason="properties must be an object",
          )
        }
        for name, field in fields {
          properties.push(
            (
              name,
              compile_rule(field, child_path(keyword_path, name), depth + 1),
            ),
          )
        }
      }
      "items" if kind == ArrayKind =>
        items = Some(compile_rule(entry, keyword_path, depth + 1))
      _ =>
        raise InvalidSchema(
          path=keyword_path,
          reason="unsupported keyword for this type",
        )
    }
  }
  if kind == ObjectKind {
    ObjectRule(required~, properties~)
  } else if items is Some(item) {
    ArrayRule(item)
  } else {
    Typed(kind)
  }
}

///|
/// Compile a strict subset of JSON Schema Draft 2020-12 for field validation.
pub fn Schema::compile(value : Json) -> Schema raise SchemaError {
  { root: compile_rule(value, "", 0), }
}

///|
fn Rule::check(
  self : Rule,
  value : Json,
  path : String,
  violations : Array[Violation],
  limit : Int32,
) -> Unit {
  guard violations.length() < limit else { return }
  let actual = kind_of(value)
  let expected = match self {
    Typed(kind) => kind
    ObjectRule(..) => ObjectKind
    ArrayRule(_) => ArrayKind
  }
  let matches = if expected == IntegerKind {
    json_is_integer(value)
  } else {
    actual == expected
  }
  if !matches {
    violations.push(
      TypeMismatch(path~, expected=expected.name(), actual=actual.name()),
    )
    return
  }
  match (self, value) {
    (ObjectRule(required~, properties~), Object(fields)) => {
      for name in required {
        if !fields.contains(name) {
          violations.push(MissingRequired(path=child_path(path, name)))
          if violations.length() >= limit {
            return
          }
        }
      }
      for field in properties {
        let (name, rule) = field
        if fields.get(name) is Some(value) {
          rule.check(value, child_path(path, name), violations, limit)
          if violations.length() >= limit {
            return
          }
        }
      }
    }
    (ArrayRule(rule), Array(values)) =>
      for index, element in values {
        rule.check(
          element,
          child_path(path, index.to_string()),
          violations,
          limit,
        )
        if violations.length() >= limit {
          return
        }
      }
    _ => ()
  }
}

///|
/// Check one JSON value. Paths are JSON Pointers, with an empty pointer for the root.
/// A non-positive limit returns an empty array.
pub fn Schema::validate(
  self : Schema,
  value : Json,
  max_violations~ : Int32 = 2_147_483_647,
) -> Array[Violation] {
  let violations = []
  self.root.check(value, "", violations, max_violations)
  violations
}
