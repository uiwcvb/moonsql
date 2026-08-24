///|
/// SQL scalar values. Comparisons propagate SQL-style unknown, which WHERE
/// treats as non-matching.
pub(all) enum Value {
  Integer(Int64)
  Text(String)
  Real(Double)
  Null
} derive(Eq, Debug)

///|
pub enum DataType {
  IntegerType
  TextType
  RealType
} derive(Eq, Debug)

///|
pub struct Column {
  name : String
  data_type : DataType
  nullable : Bool
  unique : Bool
  default_value : Value?
} derive(Eq, Debug)

///|
pub struct QueryResult {
  columns : Array[String]
  rows : Array[Array[Value]]
} derive(Eq, Debug)

///|
/// Structured errors always carry a one-based source position.
pub struct SqlError {
  message : String
  line : Int
  column : Int
} derive(Eq, Debug)

///|
pub fn Value::to_sql(self : Value) -> String {
  match self {
    Integer(v) => v.to_string()
    Text(v) => v
    Real(v) => v.to_string()
    Null => "NULL"
  }
}

///|
fn json_escape(input : String) -> String {
  let output = StringBuilder::new()
  for character in input {
    match character {
      '"' => output.write_string("\\\"")
      '\\' => output.write_string("\\\\")
      '\n' => output.write_string("\\n")
      '\r' => output.write_string("\\r")
      '\t' => output.write_string("\\t")
      '\b' => output.write_string("\\b")
      '\u{000c}' => output.write_string("\\f")
      _ => output.write_char(character)
    }
  }
  output.to_string()
}

///|
/// Encode a SQL scalar as JSON for machine-readable CLI and host integration.
pub fn Value::to_json_string(self : Value) -> String {
  match self {
    Integer(value) => value.to_string()
    Real(value) => value.to_string()
    Text(value) => "\"" + json_escape(value) + "\""
    Null => "null"
  }
}

///|
/// Stable result transport. Rows remain arrays aligned with `columns`, so a
/// repeated projection name is not lost through duplicate JSON object keys.
pub fn QueryResult::to_json_string(self : QueryResult) -> String {
  let output = StringBuilder::new()
  output.write_string("{\"columns\":[")
  for index, column in self.columns.iter2() {
    if index > 0 {
      output.write_char(',')
    }
    output.write_char('"')
    output.write_string(json_escape(column))
    output.write_char('"')
  }
  output.write_string("],\"rows\":[")
  for row_index, row in self.rows.iter2() {
    if row_index > 0 {
      output.write_char(',')
    }
    output.write_char('[')
    for value_index, value in row.iter2() {
      if value_index > 0 {
        output.write_char(',')
      }
      output.write_string(value.to_json_string())
    }
    output.write_char(']')
  }
  output.write_string("]}")
  output.to_string()
}

///|
pub fn query_results_to_json(results : Array[QueryResult]) -> String {
  "[" + results.map(fn(result) { result.to_json_string() }).join(",") + "]"
}

///|
fn value_compare(a : Value, b : Value) -> Int {
  match (a, b) {
    (Integer(x), Integer(y)) => x.compare(y)
    (Real(x), Real(y)) => x.compare(y)
    (Integer(x), Real(y)) => x.to_double().compare(y)
    (Real(x), Integer(y)) => x.compare(y.to_double())
    (Text(x), Text(y)) => string_lexicographic_compare(x, y)
    (Null, Null) => 0
    (Null, _) => -1
    (_, Null) => 1
    _ => 0
  }
}

///|
/// MoonBit's general String ordering is length-first. SQL TEXT comparison in
/// this engine uses deterministic Unicode-scalar lexicographic order instead,
/// so ORDER BY and relational predicates follow the familiar database rule.
fn string_lexicographic_compare(left : String, right : String) -> Int {
  let left_chars = left.to_array()
  let right_chars = right.to_array()
  let shared = left_chars.length().min(right_chars.length())
  for index = 0; index < shared; index = index + 1 {
    let left_value = left_chars[index].to_int()
    let right_value = right_chars[index].to_int()
    if left_value < right_value {
      return -1
    }
    if left_value > right_value {
      return 1
    }
  }
  left_chars.length().compare(right_chars.length())
}

///|
fn value_type_name(value : Value) -> String {
  match value {
    Integer(_) => "INTEGER"
    Real(_) => "REAL"
    Text(_) => "TEXT"
    Null => "NULL"
  }
}

///|
fn values_comparable(left : Value, right : Value) -> Bool {
  match (left, right) {
    (Null, _) | (_, Null) => true
    (Integer(_), Integer(_))
    | (Integer(_), Real(_))
    | (Real(_), Integer(_))
    | (Real(_), Real(_))
    | (Text(_), Text(_)) => true
    _ => false
  }
}

///|
fn coerce(value : Value, typ : DataType) -> Value? {
  match (value, typ) {
    (Integer(v), IntegerType) => Some(Integer(v))
    (Integer(v), RealType) => Some(Real(v.to_double()))
    (Real(v), RealType) => Some(Real(v))
    (Text(v), TextType) => Some(Text(v))
    (Null, _) => Some(Null)
    _ => None
  }
}
