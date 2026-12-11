///|
#derive(Eq, Debug)
pub enum FindingKind {
  BlankLine
  ByteOrderMark
  InvalidUtf8
  InvalidJson
  LineTooLong
}

///|
pub fn FindingKind::code(self : FindingKind) -> String {
  match self {
    BlankLine => "blank_line"
    ByteOrderMark => "byte_order_mark"
    InvalidUtf8 => "invalid_utf8"
    InvalidJson => "invalid_json"
    LineTooLong => "line_too_long"
  }
}

///|
#derive(Eq, Debug)
pub struct Finding {
  line : Int64
  byte_offset : Int64
  kind : FindingKind
}

///|
/// A syntactically valid record. The bytes exclude the input line delimiter.
pub struct Record {
  line : Int64
  byte_offset : Int64
  bytes : Bytes
  value : Json
}

///|
pub enum RecordOutcome {
  Accepted(Record)
  Rejected(Finding, detail~ : String?)
}

///|
priv struct SyntaxIssue {
  kind : FindingKind
  detail : String?
}

///|
#derive(Eq, Debug)
pub struct Counts {
  valid : Int64
  invalid : Int64
}

///|
pub suberror ScanError {
  InvalidLineLimit
  InputAlreadyFinished
}

///|
pub struct Scanner {
  priv pending : @buffer.Buffer
  priv max_line_bytes : Int32
  priv mut line_start : Int64
  priv mut next_offset : Int64
  priv mut oversized : Bool
  priv mut finished : Bool
  priv mut valid : Int64
  priv mut invalid : Int64
}

///|
/// The line limit excludes LF and the CR in CRLF.
pub fn Scanner::new(
  max_line_bytes~ : Int32 = 1_048_576,
) -> Scanner raise ScanError {
  guard max_line_bytes > 0 else { raise InvalidLineLimit }
  {
    pending: @buffer.Buffer(),
    max_line_bytes,
    line_start: 0L,
    next_offset: 0L,
    oversized: false,
    finished: false,
    valid: 0L,
    invalid: 0L,
  }
}

///|
fn brief_parse_error(error : @json.ParseError) -> String {
  let message = error.to_string()
  if message.length() <= 160 {
    return message
  }
  let shortened = StringBuilder()
  let mut count = 0
  for ch in message {
    if count == 160 {
      shortened.write_char('…')
      break
    }
    shortened.write_char(ch)
    count += 1
  }
  shortened.to_string()
}

///|
fn parse_line(bytes : BytesView) -> Result[Json, SyntaxIssue] {
  if bytes is [b'\xEF', b'\xBB', b'\xBF', ..] {
    return Err({ kind: ByteOrderMark, detail: None, })
  }
  let text = @utf8.decode(bytes) catch {
    _ => return Err({ kind: InvalidUtf8, detail: None, })
  }
  if text.trim().is_empty() {
    return Err({ kind: BlankLine, detail: None, })
  }
  let preserve_number_repr = true
  Ok(@json.parse(text, preserve_number_repr~)) catch {
    error => Err({ kind: InvalidJson, detail: Some(brief_parse_error(error)), })
  }
}

///|
fn Scanner::complete_line(self : Scanner, terminated : Bool) -> RecordOutcome {
  let parsed = if self.oversized {
    Err({ kind: LineTooLong, detail: None, })
  } else {
    let bytes = self.pending.to_bytes()
    let length = bytes.length()
    let end = if terminated && length > 0 && bytes[length - 1] == b'\r' {
      length - 1
    } else {
      length
    }
    if end > self.max_line_bytes {
      Err({ kind: LineTooLong, detail: None, })
    } else {
      parse_line(bytes[:end]).map(value => {
        let raw = if end == length { bytes } else { bytes[:end].to_owned() }
        (raw, value)
      })
    }
  }
  let line = self.valid + self.invalid + 1L
  let byte_offset = self.line_start
  self.pending.reset()
  self.oversized = false
  self.line_start = self.next_offset
  match parsed {
    Err(issue) => {
      self.invalid += 1L
      Rejected({ line, byte_offset, kind: issue.kind, }, detail=issue.detail)
    }
    Ok((bytes, value)) => {
      self.valid += 1L
      Accepted({ line, byte_offset, bytes, value, })
    }
  }
}

///|
fn Scanner::consume_chunk(
  self : Scanner,
  chunk : BytesView,
  consume : (RecordOutcome) -> Unit,
) -> Unit raise ScanError {
  guard !self.finished else { raise InputAlreadyFinished }
  for byte in chunk {
    self.next_offset += 1L
    if byte == b'\n' {
      consume(self.complete_line(true))
    } else if !self.oversized {
      let length = self.pending.length()
      // Keep one extra byte only when it could be the CR in a CRLF terminator.
      if length < self.max_line_bytes ||
        (length == self.max_line_bytes && byte == b'\r') {
        self.pending.write_byte(byte)
      } else {
        self.oversized = true
        self.pending.reset()
      }
    }
  }
}

///|
/// Consume an arbitrary byte chunk and return findings in input order.
pub fn Scanner::feed(
  self : Scanner,
  chunk : BytesView,
) -> Array[Finding] raise ScanError {
  let findings = []
  self.consume_chunk(chunk, outcome => {
    if outcome is Rejected(finding, ..) {
      findings.push(finding)
    }
  })
  findings
}

///|
/// Consume an arbitrary byte chunk and return all completed records and findings.
pub fn Scanner::feed_records(
  self : Scanner,
  chunk : BytesView,
) -> Array[RecordOutcome] raise ScanError {
  let outcomes = []
  self.consume_chunk(chunk, outcome => outcomes.push(outcome))
  outcomes
}

///|
/// Finish a final record that has no LF. Subsequent calls have no effect.
pub fn Scanner::finish_record(self : Scanner) -> RecordOutcome? {
  if self.finished {
    return None
  }
  self.finished = true
  if self.next_offset == self.line_start {
    None
  } else {
    Some(self.complete_line(false))
  }
}

///|
/// Validate a final record that has no LF and return its syntax finding, if any.
pub fn Scanner::finish(self : Scanner) -> Finding? {
  match self.finish_record() {
    Some(Rejected(finding, ..)) => Some(finding)
    _ => None
  }
}

///|
pub fn Scanner::counts(self : Scanner) -> Counts {
  { valid: self.valid, invalid: self.invalid, }
}
