///|
fn integer_json(value : Int64) -> Json {
  Json::number(value.to_double(), repr=value.to_string())
}

///|
fn emit_finding(finding : @inspector.Finding) -> Bool {
  let report : Json = {
    "type": "finding",
    "line": integer_json(finding.line),
    "byte_offset": integer_json(finding.byte_offset),
    "kind": Json::string(finding.kind.code()),
  }
  write_line(report.stringify())
}

///|
fn check(path : String) -> Int32 raise @inspector.ScanError {
  let fd = open_input(path)
  guard fd >= 0 else { return 2 }
  defer (if path != "-" { close_input(fd) })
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
    for finding in scanner.feed(chunk_view(buffer, count)) {
      if !emit_finding(finding) {
        return 2
      }
    }
  }
  if scanner.finish() is Some(finding) && !emit_finding(finding) {
    return 2
  }
  let counts = scanner.counts()
  let summary : Json = {
    "type": "summary",
    "valid": integer_json(counts.valid),
    "invalid": integer_json(counts.invalid),
  }
  if !write_line(summary.stringify()) {
    return 2
  }
  if counts.invalid == 0L {
    0
  } else {
    1
  }
}

///|
fn main {
  let usage = "Usage: jsonl-inspector <file|->"
  let status = match arguments()[:] {
    ["--help"] => if write_line(usage) { 0 } else { 2 }
    [path] => check(path) catch { _ => 2 }
    _ => {
      write_error(usage)
      2
    }
  }
  set_exit_code(status)
}
