///|
fn json_is_integer(value : Json) -> Bool {
  match value {
    Number(number, repr~) =>
      match repr {
        Some(text) => numeric_token_is_integer(text)
        None => number.is_finite() && number == number.trunc()
      }
    _ => false
  }
}

///|
// A decimal exponent shifts the point. Trailing zeroes do not contribute
// to the fractional part, so we only need to find the last nonzero digit.
fn numeric_token_is_integer(text : String) -> Bool {
  let exponent_at = text
    .find("e")
    .unwrap_or(text.find("E").unwrap_or(text.length()))
  let significand = text[:exponent_at]
  let fractional_digits = match significand.find(".") {
    Some(point) => (significand.length() - point - 1).to_int64()
    None => 0L
  }
  let mut trailing_zeros = 0L
  let mut last = significand.length() - 1
  while last >= 0 {
    match significand[last] {
      '0' => trailing_zeros += 1L
      '.' => ()
      '-' => return true
      _ => break
    }
    last -= 1
  }
  if last < 0 {
    return true
  }
  let required_exponent = fractional_digits - trailing_zeros
  if exponent_at == text.length() {
    return required_exponent <= 0L
  }
  let exponent = text[exponent_at + 1:]
  let negative = exponent.has_prefix("-")
  let start = if negative || exponent.has_prefix("+") { 1 } else { 0 }
  let bound = text.length().to_int64() + 1L
  let mut magnitude = 0L
  for digit in exponent[start:] {
    magnitude = magnitude * 10L + (digit.to_int() - '0'.to_int()).to_int64()
    if magnitude >= bound {
      // A larger exponent cannot change the answer and need not fit Int64.
      return !negative
    }
  }
  let signed_exponent = if negative { -magnitude } else { magnitude }
  signed_exponent >= required_exponent
}
