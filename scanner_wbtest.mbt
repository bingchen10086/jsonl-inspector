///|
test "record boundaries and byte offsets are independent of chunk boundaries" {
  let input = b"{\"\xe5\xad\x97\":1}\r\nbad\n\xff\ntrue"
  for split in 0..<(input.length() + 1) {
    let scanner = Scanner::new()
    let findings = scanner.feed(input[:split])
    for finding in scanner.feed(input[split:]) {
      findings.push(finding)
    }
    assert_eq(findings, [
      { line: 2L, byte_offset: 11L, kind: InvalidJson, },
      { line: 3L, byte_offset: 15L, kind: InvalidUtf8, },
    ])
    assert_eq(scanner.finish(), None)
    assert_eq(scanner.counts(), { valid: 2L, invalid: 2L, })
  }
}

///|
test "a line at the byte limit accepts CRLF and an oversized line is skipped" {
  let scanner = Scanner::new(max_line_bytes=4)
  assert_eq(scanner.feed(b"null\r"), [])
  assert_eq(scanner.feed(b"\n12345"), [])
  assert_eq(scanner.feed(b"999\r\n0\n"), [
    { line: 2L, byte_offset: 6L, kind: LineTooLong, },
  ])
  assert_eq(scanner.finish(), None)
  assert_eq(scanner.counts(), { valid: 2L, invalid: 1L, })
}

///|
test "blank lines and a UTF-8 BOM are reported and trailing LF adds no line" {
  let scanner = Scanner::new()
  assert_eq(scanner.feed(b"\xef\xbb\xbf{}\n\r\n \t\n[]\n"), [
    { line: 1L, byte_offset: 0L, kind: ByteOrderMark, },
    { line: 2L, byte_offset: 6L, kind: BlankLine, },
    { line: 3L, byte_offset: 8L, kind: BlankLine, },
  ])
  assert_eq(scanner.finish(), None)
  assert_eq(scanner.counts(), { valid: 1L, invalid: 3L, })
}

///|
test "end of input validates a pending record only once" {
  let scanner = Scanner::new()
  assert_eq(scanner.feed(b"{}\n{"), [])
  assert_eq(
    scanner.finish(),
    Some({ line: 2L, byte_offset: 3L, kind: InvalidJson, }),
  )
  assert_eq(scanner.finish(), None)
  let result = Ok(scanner.feed(b"[]\n")) catch { error => Err(error) }
  assert_true(result is Err(InputAlreadyFinished))
  assert_eq(scanner.counts(), { valid: 1L, invalid: 1L, })
}

///|
test "empty input contains zero records" {
  let scanner = Scanner::new()
  assert_eq(scanner.feed(b""), [])
  assert_eq(scanner.finish(), None)
  assert_eq(scanner.counts(), { valid: 0L, invalid: 0L, })
}

///|
test "an oversized final record is reported without a line terminator" {
  let scanner = Scanner::new(max_line_bytes=4)
  assert_eq(scanner.feed(b"null\r"), [])
  assert_eq(
    scanner.finish(),
    Some({ line: 1L, byte_offset: 0L, kind: LineTooLong, }),
  )
  assert_eq(scanner.counts(), { valid: 0L, invalid: 1L, })
}

///|
test "deeply nested JSON is validated and a malformed record does not stop the scan" {
  let scanner = Scanner::new()
  let prefix = "[".repeat(512) + "0"
  let valid = prefix + "]".repeat(512)
  let invalid = prefix + "]".repeat(511)
  let input = @utf8.encode(valid + "\n" + invalid + "\n[]")
  assert_eq(scanner.feed(input), [
    { line: 2L, byte_offset: 1026L, kind: InvalidJson, },
  ])
  assert_eq(scanner.finish(), None)
  assert_eq(scanner.counts(), { valid: 2L, invalid: 1L, })
}

///|
test "record API preserves exact JSON bytes and emits results in input order" {
  let scanner = Scanner::new()
  let outcomes = scanner.feed_records(b" 1.00e+2 \r\nnope\n")
  guard outcomes is [Accepted(first), Rejected(second, detail=Some(detail))] else {
    fail("expected an accepted record followed by a syntax finding")
  }
  assert_eq(first.line, 1L)
  assert_eq(first.byte_offset, 0L)
  assert_eq(first.bytes, b" 1.00e+2 ")
  assert_true(first.value is Number(100.0, repr=Some("1.00e+2")))
  assert_eq(second.line, 2L)
  assert_eq(second.byte_offset, 11L)
  assert_eq(second.kind, InvalidJson)
  assert_true(detail.has_prefix("Invalid character"))
  assert_eq(scanner.feed(b"null\ntrue"), [])
  guard scanner.finish_record() is Some(Accepted(final_record)) else {
    fail("expected the last unterminated record")
  }
  assert_eq(final_record.line, 4L)
  assert_eq(final_record.byte_offset, 21L)
  assert_eq(final_record.bytes, b"true")
  assert_eq(first.bytes, b" 1.00e+2 ")
  assert_eq(scanner.counts(), { valid: 3L, invalid: 1L, })
}

///|
test "reports an incomplete JSON record at end of input" {
  let scanner = Scanner::new()
  assert_eq(scanner.feed(b"{\"message\":"), [])
  guard scanner.finish_record() is Some(Rejected(finding, detail=Some(detail))) else {
    fail("expected a syntax finding with parser detail")
  }
  assert_eq(finding.line, 1L)
  assert_eq(finding.byte_offset, 0L)
  assert_eq(detail, "Unexpected end of file")
}
