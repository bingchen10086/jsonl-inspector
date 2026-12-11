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
fn validate_line(bytes : BytesView) -> FindingKind? {
  if bytes is [b'\xEF', b'\xBB', b'\xBF', ..] {
    return Some(ByteOrderMark)
  }
  let text = @utf8.decode(bytes) catch { _ => return Some(InvalidUtf8) }
  if text.trim().is_empty() {
    return Some(BlankLine)
  }
  ignore(@json.parse(text) catch { _ => return Some(InvalidJson) })
  None
}

///|
fn Scanner::complete_line(self : Scanner, terminated : Bool) -> Finding? {
  let kind = if self.oversized {
    Some(LineTooLong)
  } else {
    let bytes = self.pending.to_bytes()
    let length = bytes.length()
    let end = if terminated && length > 0 && bytes[length - 1] == b'\r' {
      length - 1
    } else {
      length
    }
    if end > self.max_line_bytes {
      Some(LineTooLong)
    } else {
      validate_line(bytes[:end])
    }
  }
  let line = self.valid + self.invalid + 1L
  let byte_offset = self.line_start
  self.pending.reset()
  self.oversized = false
  self.line_start = self.next_offset
  match kind {
    Some(kind) => {
      self.invalid += 1L
      Some({ line, byte_offset, kind, })
    }
    None => {
      self.valid += 1L
      None
    }
  }
}

///|
/// Consume an arbitrary byte chunk and return findings in input order.
pub fn Scanner::feed(
  self : Scanner,
  chunk : BytesView,
) -> Array[Finding] raise ScanError {
  guard !self.finished else { raise InputAlreadyFinished }
  let findings = []
  for byte in chunk {
    self.next_offset += 1L
    if byte == b'\n' {
      if self.complete_line(true) is Some(finding) {
        findings.push(finding)
      }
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
  findings
}

///|
/// Validate a final record that has no LF. Subsequent calls have no effect.
pub fn Scanner::finish(self : Scanner) -> Finding? {
  if self.finished {
    return None
  }
  self.finished = true
  if self.next_offset == self.line_start {
    None
  } else {
    self.complete_line(false)
  }
}

///|
pub fn Scanner::counts(self : Scanner) -> Counts {
  { valid: self.valid, invalid: self.invalid, }
}
