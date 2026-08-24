///|
pub enum TokenKind {
  Keyword(String)
  Identifier(String)
  IntegerLiteral(Int64)
  RealLiteral(Double)
  StringLiteral(String)
  Symbol(String)
  Eof
} derive(Eq, Debug)

///|
pub struct Token {
  kind : TokenKind
  line : Int
  column : Int
} derive(Eq, Debug)

///|
fn is_keyword(s : String) -> Bool {
  match s {
    "CREATE"
    | "ALTER"
    | "TABLE"
    | "ADD"
    | "COLUMN"
    | "DEFAULT"
    | "UNIQUE"
    | "RENAME"
    | "TO"
    | "INSERT"
    | "INTO"
    | "VALUES"
    | "SELECT"
    | "AS"
    | "DISTINCT"
    | "COUNT"
    | "SUM"
    | "AVG"
    | "MIN"
    | "MAX"
    | "FROM"
    | "WHERE"
    | "UPDATE"
    | "SET"
    | "DELETE"
    | "DROP"
    | "ORDER"
    | "BY"
    | "ASC"
    | "DESC"
    | "LIMIT"
    | "OFFSET"
    | "AND"
    | "OR"
    | "NOT"
    | "IS"
    | "LIKE"
    | "IN"
    | "BETWEEN"
    | "IF"
    | "EXISTS"
    | "INTEGER"
    | "TEXT"
    | "REAL"
    | "NULL" => true
    _ => false
  }
}

///|
fn digit_value(c : Char) -> Int {
  c.to_int() - '0'.to_int()
}

///|
fn parse_integer_literal(raw : String) -> Result[Int64, String] {
  let digits = if raw.has_prefix("-") { raw[1:] } else { raw }
  let boundary = if raw.has_prefix("-") {
    "9223372036854775808"
  } else {
    "9223372036854775807"
  }
  if digits.length() > 19 ||
    (digits.length() == 19 && digits.compare(boundary) > 0) {
    return Err("integer literal is outside Int64 range")
  }
  if raw == "-9223372036854775808" {
    return Ok(-9223372036854775807L - 1L)
  }
  let mut value = 0L
  let mut negative = false
  for index, c in raw.to_array().iter2() {
    if index == 0 && c == '-' {
      negative = true
      continue
    }
    value = value * 10L + digit_value(c).to_int64()
  }
  Ok(if negative { -value } else { value })
}

///|
fn parse_real_literal(raw : String) -> Double {
  let mut value = 0.0
  let mut scale = 1.0
  let mut fractional = false
  let mut negative = false
  for index, c in raw.to_array().iter2() {
    if index == 0 && c == '-' {
      negative = true
    } else if c == '.' {
      fractional = true
    } else if fractional {
      scale = scale * 10.0
      value = value + digit_value(c).to_double() / scale
    } else {
      value = value * 10.0 + digit_value(c).to_double()
    }
  }
  if negative {
    -value
  } else {
    value
  }
}

///|
/// A small UTF-16-safe lexer for SQL's ASCII grammar and Unicode identifier tails.
pub fn lex(source : String) -> Result[Array[Token], SqlError] {
  let chars = source.to_array()
  let out : Array[Token] = []
  let mut i = 0
  let mut line = 1
  let mut col = 1
  while i < chars.length() {
    let c = chars[i]
    if c == ' ' || c == '\t' || c == '\r' {
      i = i + 1
      col = col + 1
      continue
    }
    if c == '\n' {
      i = i + 1
      line = line + 1
      col = 1
      continue
    }
    if c == '-' && i + 1 < chars.length() && chars[i + 1] == '-' {
      // SQL line comments end before the newline so the normal newline branch
      // remains the single source of line/column updates.
      i = i + 2
      col = col + 2
      while i < chars.length() && chars[i] != '\n' {
        i = i + 1
        col = col + 1
      }
      continue
    }
    let start = col
    if c.is_ascii_alphabetic() || c == '_' {
      let b = StringBuilder::new()
      while i < chars.length() &&
            (
              chars[i].is_ascii_alphabetic() ||
              chars[i].is_ascii_digit() ||
              chars[i] == '_'
            ) {
        b.write_char(chars[i])
        i = i + 1
        col = col + 1
      }
      let raw = b.to_string()
      let upper = raw.to_upper()
      out.push({
        kind: if is_keyword(upper) {
          Keyword(upper)
        } else {
          Identifier(raw)
        },
        line,
        column: start,
      })
      continue
    }
    if c.is_ascii_digit() ||
      (c == '-' && i + 1 < chars.length() && chars[i + 1].is_ascii_digit()) {
      let b = StringBuilder::new()
      let mut dot = false
      if c == '-' {
        b.write_char(c)
        i = i + 1
        col = col + 1
      }
      while i < chars.length() &&
            (chars[i].is_ascii_digit() || (!dot && chars[i] == '.')) {
        if chars[i] == '.' {
          dot = true
        }
        b.write_char(chars[i])
        i = i + 1
        col = col + 1
      }
      let raw = b.to_string()
      if dot {
        out.push({
          kind: RealLiteral(parse_real_literal(raw)),
          line,
          column: start,
        })
      } else {
        match parse_integer_literal(raw) {
          Ok(value) =>
            out.push({ kind: IntegerLiteral(value), line, column: start })
          Err(message) => return Err({ message, line, column: start })
        }
      }
      continue
    }
    if c == '\'' {
      i = i + 1
      col = col + 1
      let b = StringBuilder::new()
      let mut closed = false
      while i < chars.length() {
        if chars[i] == '\'' {
          if i + 1 < chars.length() && chars[i + 1] == '\'' {
            b.write_char('\'')
            i = i + 2
            col = col + 2
          } else {
            i = i + 1
            col = col + 1
            closed = true
            break
          }
        } else {
          b.write_char(chars[i])
          i = i + 1
          col = col + 1
        }
      }
      if !closed {
        return Err({ message: "unterminated string", line, column: start })
      }
      out.push({ kind: StringLiteral(b.to_string()), line, column: start })
      continue
    }
    let mut sym = c.to_string()
    if i + 1 < chars.length() {
      let pair = sym + chars[i + 1].to_string()
      if pair == "<>" || pair == "<=" || pair == ">=" {
        sym = pair
        i = i + 1
        col = col + 1
      }
    }
    if sym == "(" ||
      sym == ")" ||
      sym == "," ||
      sym == "*" ||
      sym == ";" ||
      sym == "=" ||
      sym == "<>" ||
      sym == "<" ||
      sym == ">" ||
      sym == "<=" ||
      sym == ">=" {
      out.push({ kind: Symbol(sym), line, column: start })
      i = i + 1
      col = col + 1
    } else {
      return Err({ message: "unexpected character", line, column: start })
    }
  }
  out.push({ kind: Eof, line, column: col })
  Ok(out)
}
