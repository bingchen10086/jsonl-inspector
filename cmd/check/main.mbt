///|
fn integer_json(value : Int64) -> Json {
  Json::number(value.to_double(), repr=value.to_string())
}

///|
fn emit_finding(finding : @inspector.Finding, detail : String?) -> Bool {
  let fields = Map([
    ("type", Json::string("finding")),
    ("line", integer_json(finding.line)),
    ("byte_offset", integer_json(finding.byte_offset)),
    ("kind", Json::string(finding.kind.code())),
  ])
  if detail is Some(message) {
    fields["detail"] = Json::string(message)
  }
  write_line(Json::object(fields).stringify())
}

///|
fn violation_json(violation : @schema.Violation) -> Json {
  match violation {
    @schema.MissingRequired(path~) =>
      { "kind": "missing_required", "path": Json::string(path) }
    @schema.TypeMismatch(path~, expected~, actual~) =>
      {
        "kind": "type_mismatch",
        "path": Json::string(path),
        "expected": Json::string(expected),
        "actual": Json::string(actual),
      }
  }
}

///|
priv struct Checker {
  schema : @schema.Schema?
  clean : CleanOutput?
  mut valid : Int64
  mut invalid : Int64
}

///|
let displayed_violation_limit = 64

///|
fn Checker::handle(self : Checker, outcome : @inspector.RecordOutcome) -> Bool {
  match outcome {
    @inspector.Rejected(finding, detail~) => {
      self.invalid += 1L
      emit_finding(finding, detail)
    }
    @inspector.Accepted(record) => {
      if self.schema is Some(schema) {
        let violations = schema.validate(
          record.value,
          max_violations=displayed_violation_limit + 1,
        )
        if !violations.is_empty() {
          self.invalid += 1L
          let truncated = violations.length() > displayed_violation_limit
          if truncated {
            ignore(violations.pop())
          }
          let report : Json = {
            "type": "finding",
            "line": integer_json(record.line),
            "byte_offset": integer_json(record.byte_offset),
            "kind": "schema_violation",
            "violations": Json::array(violations.map(violation_json)),
            "violations_truncated": Json::boolean(truncated),
          }
          return write_line(report.stringify())
        }
      }
      self.valid += 1L
      match self.clean {
        Some(output) => write_clean_record(output, record.bytes)
        None => true
      }
    }
  }
}

///|
fn check(options : Options) -> Int32 raise {
  let schema = match options.schema_path {
    Some(path) => Some(load_schema(path))
    None => None
  }
  let fd = open_input(options.input)
  guard fd >= 0 else { return 2 }
  defer (if options.input != "-" { close_input(fd) })
  let clean = match options.clean_path {
    Some(path) => {
      let output = open_clean_output(path)
      guard clean_output_is_open(output) else { return 2 }
      Some(output)
    }
    None => None
  }
  defer (if clean is Some(output) { discard_clean_output(output) })
  let checker = { schema, clean, valid: 0L, invalid: 0L, }
  let scanner = @inspector.Scanner::new()
  let buffer = FixedArray::make(65_536, b'\x00')
  while true {
    let count = read_chunk(fd, buffer)
    if count < 0 {
      return 2
    }
    if count == 0 {
      break
    }
    for outcome in scanner.feed_records(chunk_view(buffer, count)) {
      if !checker.handle(outcome) {
        return 2
      }
    }
  }
  if scanner.finish_record() is Some(outcome) && !checker.handle(outcome) {
    return 2
  }
  if clean is Some(output) && !publish_clean_output(output) {
    return 2
  }
  let summary : Json = {
    "type": "summary",
    "valid": integer_json(checker.valid),
    "invalid": integer_json(checker.invalid),
  }
  if !write_line(summary.stringify()) {
    return 2
  }
  if checker.invalid == 0L {
    0
  } else {
    1
  }
}

///|
fn main {
  let status = match arguments()[:] {
    ["--help"] => if write_line(usage) { 0 } else { 2 }
    args =>
      check(parse_options(args)) catch {
        InvalidArguments(reason) => {
          write_error("jsonl-inspector: \{reason}\n\{usage}")
          2
        }
        InvalidSchemaFile(reason) => {
          write_error("jsonl-inspector: invalid schema: \{reason}")
          2
        }
        FileError => 2
        _ => {
          write_error("jsonl-inspector: scan failed")
          2
        }
      }
  }
  set_exit_code(status)
}
