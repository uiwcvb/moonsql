///|
priv struct Parser {
  tokens : Array[Token]
  mut pos : Int
}

///|
fn Parser::peek(self : Parser) -> Token {
  self.tokens[self.pos]
}

///|
fn Parser::advance(self : Parser) -> Token {
  let t = self.peek()
  self.pos = self.pos + 1
  t
}

///|
fn Parser::error(self : Parser, message : String) -> SqlError {
  let t = self.peek()
  { message, line: t.line, column: t.column }
}

///|
fn Parser::take_keyword(self : Parser, word : String) -> Bool {
  match self.peek().kind {
    Keyword(k) if k == word => {
      ignore(self.advance())
      true
    }
    _ => false
  }
}

///|
fn Parser::take_symbol(self : Parser, symbol : String) -> Bool {
  match self.peek().kind {
    Symbol(s) if s == symbol => {
      ignore(self.advance())
      true
    }
    _ => false
  }
}

///|
fn Parser::expect_keyword(
  self : Parser,
  word : String,
) -> Result[Unit, SqlError] {
  if self.take_keyword(word) {
    Ok(())
  } else {
    Err(self.error("expected " + word))
  }
}

///|
fn Parser::expect_symbol(
  self : Parser,
  symbol : String,
) -> Result[Unit, SqlError] {
  if self.take_symbol(symbol) {
    Ok(())
  } else {
    Err(self.error("expected '" + symbol + "'"))
  }
}

///|
fn Parser::identifier(self : Parser) -> Result[String, SqlError] {
  let token = self.advance()
  match token.kind {
    Identifier(v) => Ok(v)
    _ =>
      Err({
        message: "expected identifier",
        line: token.line,
        column: token.column,
      })
  }
}

///|
fn Parser::value(self : Parser) -> Result[Value, SqlError] {
  let token = self.advance()
  match token.kind {
    IntegerLiteral(v) => Ok(Integer(v))
    RealLiteral(v) => Ok(Real(v))
    StringLiteral(v) => Ok(Text(v))
    Keyword("NULL") => Ok(Null)
    _ =>
      Err({
        message: "expected literal value",
        line: token.line,
        column: token.column,
      })
  }
}

///|
fn Parser::data_type(self : Parser) -> Result[DataType, SqlError] {
  if self.take_keyword("INTEGER") {
    Ok(IntegerType)
  } else if self.take_keyword("TEXT") {
    Ok(TextType)
  } else if self.take_keyword("REAL") {
    Ok(RealType)
  } else {
    Err(self.error("expected INTEGER, TEXT, or REAL"))
  }
}

///|
fn Parser::column_definition(
  self : Parser,
  name : String,
  data_type : DataType,
) -> Result[Column, SqlError] {
  let mut nullable = true
  let mut unique = false
  let mut default_value : Value? = None
  let mut saw_nullability = false
  let mut saw_unique = false
  let mut saw_default = false
  while true {
    if self.take_keyword("NOT") {
      if saw_nullability {
        return Err(self.error("duplicate NOT NULL constraint"))
      }
      match self.expect_keyword("NULL") {
        Ok(_) => ()
        Err(problem) => return Err(problem)
      }
      nullable = false
      saw_nullability = true
    } else if self.take_keyword("UNIQUE") {
      if saw_unique {
        return Err(self.error("duplicate UNIQUE constraint"))
      }
      unique = true
      saw_unique = true
    } else if self.take_keyword("DEFAULT") {
      if saw_default {
        return Err(self.error("duplicate DEFAULT constraint"))
      }
      let raw = match self.value() {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      let value = match coerce(raw, data_type) {
        Some(value) => value
        None => return Err(self.error("default value has incompatible type"))
      }
      default_value = Some(value)
      saw_default = true
    } else {
      break
    }
  }
  if !nullable && default_value == Some(Null) {
    return Err(self.error("NOT NULL column cannot default to NULL"))
  }
  Ok({ name, data_type, nullable, unique, default_value })
}

///|
fn Parser::primary(self : Parser) -> Result[Expr, SqlError] {
  if self.take_symbol("(") {
    let e = match self.expression() {
      Ok(value) => value
      Err(problem) => return Err(problem)
    }
    match self.expect_symbol(")") {
      Err(problem) => return Err(problem)
      Ok(_) => ()
    }
    return Ok(e)
  }
  match self.peek().kind {
    Identifier(_) =>
      match self.identifier() {
        Ok(value) => Ok(ColumnRef(value))
        Err(problem) => Err(problem)
      }
    IntegerLiteral(_) | RealLiteral(_) | StringLiteral(_) | Keyword("NULL") =>
      match self.value() {
        Ok(value) => Ok(Literal(value))
        Err(problem) => Err(problem)
      }
    _ => Err(self.error("expected expression"))
  }
}

///|
fn Parser::comparison(self : Parser) -> Result[Expr, SqlError] {
  let left = match self.primary() {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  if self.take_keyword("IS") {
    let negated = self.take_keyword("NOT")
    if !self.take_keyword("NULL") {
      return Err(self.error("expected NULL after IS or IS NOT"))
    }
    return Ok(Binary(left, if negated { IsNot } else { Is }, Literal(Null)))
  }
  let comparison_negated = self.take_keyword("NOT")
  if self.take_keyword("LIKE") {
    return match self.primary() {
      Ok(right) =>
        Ok(Binary(left, if comparison_negated { NotLike } else { Like }, right))
      Err(problem) => Err(problem)
    }
  }
  if self.take_keyword("IN") {
    match self.expect_symbol("(") {
      Err(problem) => return Err(problem)
      Ok(_) => ()
    }
    if self.take_symbol(")") {
      return Err(self.error("IN list cannot be empty"))
    }
    let values : Array[Expr] = []
    while true {
      match self.primary() {
        Ok(value) => values.push(value)
        Err(problem) => return Err(problem)
      }
      if self.take_symbol(")") {
        break
      }
      match self.expect_symbol(",") {
        Err(problem) => return Err(problem)
        Ok(_) => ()
      }
    }
    return Ok(InList(left, values, comparison_negated))
  }
  if self.take_keyword("BETWEEN") {
    let lower = match self.primary() {
      Ok(value) => value
      Err(problem) => return Err(problem)
    }
    match self.expect_keyword("AND") {
      Ok(_) => ()
      Err(problem) => return Err(problem)
    }
    let upper = match self.primary() {
      Ok(value) => value
      Err(problem) => return Err(problem)
    }
    return Ok(Between(left, lower, upper, comparison_negated))
  }
  if comparison_negated {
    return Err(
      self.error("expected LIKE, IN, or BETWEEN after NOT in comparison"),
    )
  }
  let op = match self.peek().kind {
    Symbol("=") => Some(Eq)
    Symbol("<>") => Some(Ne)
    Symbol("<") => Some(Lt)
    Symbol(">") => Some(Gt)
    Symbol("<=") => Some(Le)
    Symbol(">=") => Some(Ge)
    _ => None
  }
  match op {
    None => Ok(left)
    Some(o) => {
      ignore(self.advance())
      match self.primary() {
        Ok(right) => Ok(Binary(left, o, right))
        Err(problem) => Err(problem)
      }
    }
  }
}

///|
fn Parser::negation(self : Parser) -> Result[Expr, SqlError] {
  if self.take_keyword("NOT") {
    match self.negation() {
      Ok(value) => Ok(NotExpr(value))
      Err(problem) => Err(problem)
    }
  } else {
    self.comparison()
  }
}

///|
fn Parser::conjunction(self : Parser) -> Result[Expr, SqlError] {
  let mut e = match self.negation() {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  while self.take_keyword("AND") {
    let right = match self.negation() {
      Ok(value) => value
      Err(problem) => return Err(problem)
    }
    e = Binary(e, And, right)
  }
  Ok(e)
}

///|
fn Parser::expression(self : Parser) -> Result[Expr, SqlError] {
  let mut e = match self.conjunction() {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  while self.take_keyword("OR") {
    let right = match self.conjunction() {
      Ok(value) => value
      Err(problem) => return Err(problem)
    }
    e = Binary(e, Or, right)
  }
  Ok(e)
}

///|
fn Parser::where_clause(self : Parser) -> Result[Expr?, SqlError] {
  if self.take_keyword("WHERE") {
    match self.expression() {
      Ok(value) => Ok(Some(value))
      Err(problem) => Err(problem)
    }
  } else {
    Ok(None)
  }
}

///|
fn Parser::create(self : Parser) -> Result[Statement, SqlError] {
  match self.expect_keyword("TABLE") {
    Err(problem) => return Err(problem)
    Ok(_) => ()
  }
  let if_not_exists = if self.take_keyword("IF") {
    match self.expect_keyword("NOT") {
      Err(problem) => return Err(problem)
      Ok(_) => ()
    }
    match self.expect_keyword("EXISTS") {
      Err(problem) => return Err(problem)
      Ok(_) => ()
    }
    true
  } else {
    false
  }
  let name = match self.identifier() {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  match self.expect_symbol("(") {
    Err(problem) => return Err(problem)
    Ok(_) => ()
  }
  let columns : Array[Column] = []
  while true {
    let column_name = match self.identifier() {
      Ok(value) => value
      Err(problem) => return Err(problem)
    }
    let data_type = match self.data_type() {
      Ok(value) => value
      Err(problem) => return Err(problem)
    }
    let column = match self.column_definition(column_name, data_type) {
      Ok(value) => value
      Err(problem) => return Err(problem)
    }
    columns.push(column)
    if self.take_symbol(")") {
      break
    }
    match self.expect_symbol(",") {
      Err(problem) => return Err(problem)
      Ok(_) => ()
    }
  }
  Ok(
    if if_not_exists {
      CreateTableIfNotExists(name, columns)
    } else {
      CreateTable(name, columns)
    },
  )
}

///|
fn Parser::alter_table(self : Parser) -> Result[Statement, SqlError] {
  match self.expect_keyword("TABLE") {
    Ok(_) => ()
    Err(problem) => return Err(problem)
  }
  let table = match self.identifier() {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  if self.take_keyword("ADD") {
    ignore(self.take_keyword("COLUMN"))
    let name = match self.identifier() {
      Ok(value) => value
      Err(problem) => return Err(problem)
    }
    let data_type = match self.data_type() {
      Ok(value) => value
      Err(problem) => return Err(problem)
    }
    return self
      .column_definition(name, data_type)
      .map(fn(column) { AlterTableAddColumn(table, column) })
  }
  if self.take_keyword("DROP") {
    ignore(self.take_keyword("COLUMN"))
    return match self.identifier() {
      Ok(name) => Ok(AlterTableDropColumn(table, name))
      Err(problem) => Err(problem)
    }
  }
  match self.expect_keyword("RENAME") {
    Ok(_) => ()
    Err(problem) => return Err(problem)
  }
  if self.take_keyword("COLUMN") {
    let old_name = match self.identifier() {
      Ok(value) => value
      Err(problem) => return Err(problem)
    }
    match self.expect_keyword("TO") {
      Ok(_) => ()
      Err(problem) => return Err(problem)
    }
    match self.identifier() {
      Ok(new_name) => Ok(AlterTableRenameColumn(table, old_name, new_name))
      Err(problem) => Err(problem)
    }
  } else {
    match self.expect_keyword("TO") {
      Ok(_) => ()
      Err(problem) => return Err(problem)
    }
    match self.identifier() {
      Ok(new_name) => Ok(AlterTableRename(table, new_name))
      Err(problem) => Err(problem)
    }
  }
}

///|
fn Parser::insert(self : Parser) -> Result[Statement, SqlError] {
  match self.expect_keyword("INTO") {
    Err(problem) => return Err(problem)
    Ok(_) => ()
  }
  let name = match self.identifier() {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  let columns : Array[String] = []
  if self.take_symbol("(") {
    while true {
      match self.identifier() {
        Ok(column) => columns.push(column)
        Err(problem) => return Err(problem)
      }
      if self.take_symbol(")") {
        break
      }
      match self.expect_symbol(",") {
        Err(problem) => return Err(problem)
        Ok(_) => ()
      }
    }
  }
  match self.expect_keyword("VALUES") {
    Err(problem) => return Err(problem)
    Ok(_) => ()
  }
  let rows : Array[Array[Value]] = []
  while true {
    match self.expect_symbol("(") {
      Err(problem) => return Err(problem)
      Ok(_) => ()
    }
    let row : Array[Value] = []
    while true {
      match self.value() {
        Ok(value) => row.push(value)
        Err(problem) => return Err(problem)
      }
      if self.take_symbol(")") {
        break
      }
      match self.expect_symbol(",") {
        Err(problem) => return Err(problem)
        Ok(_) => ()
      }
    }
    rows.push(row)
    if !self.take_symbol(",") {
      break
    }
  }
  Ok(
    if columns.length() == 0 {
      Insert(name, rows)
    } else {
      InsertColumns(name, columns, rows)
    },
  )
}

///|
fn Parser::take_aggregate_name(self : Parser) -> String? {
  if self.take_keyword("COUNT") {
    Some("COUNT")
  } else if self.take_keyword("SUM") {
    Some("SUM")
  } else if self.take_keyword("AVG") {
    Some("AVG")
  } else if self.take_keyword("MIN") {
    Some("MIN")
  } else if self.take_keyword("MAX") {
    Some("MAX")
  } else {
    None
  }
}

///|
fn Parser::aggregate_projection(
  self : Parser,
  function : String,
) -> Result[Projection, SqlError] {
  match self.expect_symbol("(") {
    Err(problem) => return Err(problem)
    Ok(_) => ()
  }
  let argument = if function == "COUNT" && self.take_symbol("*") {
    None
  } else {
    match self.identifier() {
      Ok(name) => Some(name)
      Err(problem) => return Err(problem)
    }
  }
  match self.expect_symbol(")") {
    Err(problem) => return Err(problem)
    Ok(_) => ()
  }
  match (function, argument) {
    ("COUNT", None) => Ok(CountAll)
    ("COUNT", Some(name)) => Ok(CountColumn(name))
    ("SUM", Some(name)) => Ok(SumColumn(name))
    ("AVG", Some(name)) => Ok(AvgColumn(name))
    ("MIN", Some(name)) => Ok(MinColumn(name))
    ("MAX", Some(name)) => Ok(MaxColumn(name))
    _ => Err(self.error("aggregate requires a column argument"))
  }
}

///|
fn Parser::optional_projection_alias(
  self : Parser,
  projection : Projection,
) -> Result[Projection, SqlError] {
  if !self.take_keyword("AS") {
    return Ok(projection)
  }
  match self.identifier() {
    Ok(heading) => Ok(AliasedProjection(projection, heading))
    Err(problem) => Err(problem)
  }
}

///|
fn Parser::projection_column(
  self : Parser,
) -> Result[ProjectionColumn, SqlError] {
  let name = match self.identifier() {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  if self.take_keyword("AS") {
    match self.identifier() {
      Ok(heading) => Ok({ name, output_name: Some(heading) })
      Err(problem) => Err(problem)
    }
  } else {
    Ok({ name, output_name: None })
  }
}

///|
fn Parser::select(self : Parser) -> Result[Statement, SqlError] {
  let distinct = self.take_keyword("DISTINCT")
  let aggregate = self.take_aggregate_name()
  let projection = if aggregate is Some(_) {
    if distinct {
      return Err(self.error("DISTINCT cannot be combined with an aggregate"))
    }
    let aggregates : Array[Projection] = []
    match self.aggregate_projection(aggregate.unwrap()) {
      Ok(value) =>
        match self.optional_projection_alias(value) {
          Ok(value) => aggregates.push(value)
          Err(problem) => return Err(problem)
        }
      Err(problem) => return Err(problem)
    }
    while self.take_symbol(",") {
      let function = match self.take_aggregate_name() {
        Some(value) => value
        None =>
          return Err(
            self.error(
              "aggregate projection cannot mix aggregate and ordinary columns without GROUP BY",
            ),
          )
      }
      match self.aggregate_projection(function) {
        Ok(value) =>
          match self.optional_projection_alias(value) {
            Ok(value) => aggregates.push(value)
            Err(problem) => return Err(problem)
          }
        Err(problem) => return Err(problem)
      }
    }
    if aggregates.length() == 1 {
      aggregates[0]
    } else {
      AggregateColumns(aggregates)
    }
  } else if self.take_symbol("*") {
    if distinct {
      DistinctAllColumns
    } else {
      AllColumns
    }
  } else {
    let names : Array[ProjectionColumn] = []
    match self.projection_column() {
      Ok(value) => names.push(value)
      Err(problem) => return Err(problem)
    }
    while self.take_symbol(",") {
      match self.projection_column() {
        Ok(value) => names.push(value)
        Err(problem) => return Err(problem)
      }
    }
    if distinct {
      DistinctNamedColumns(names)
    } else {
      NamedColumns(names)
    }
  }
  match self.expect_keyword("FROM") {
    Err(problem) => return Err(problem)
    Ok(_) => ()
  }
  let name = match self.identifier() {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  let filter = match self.where_clause() {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  let order : Array[OrderSpec] = []
  if self.take_keyword("ORDER") {
    match self.expect_keyword("BY") {
      Err(problem) => return Err(problem)
      Ok(_) => ()
    }
    while true {
      let column = match self.identifier() {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      let descending = if self.take_keyword("DESC") {
        true
      } else {
        ignore(self.take_keyword("ASC"))
        false
      }
      order.push({ column, descending })
      if !self.take_symbol(",") {
        break
      }
    }
  }
  let mut limit : Int? = None
  let mut offset = 0
  if self.take_keyword("LIMIT") {
    match self.advance().kind {
      IntegerLiteral(v) =>
        if v < 0L {
          return Err(self.error("LIMIT must be non-negative"))
        } else {
          limit = Some(v.to_int())
        }
      _ => return Err(self.error("expected integer LIMIT"))
    }
  }
  if self.take_keyword("OFFSET") {
    match self.advance().kind {
      IntegerLiteral(v) =>
        if v < 0L {
          return Err(self.error("OFFSET must be non-negative"))
        } else {
          offset = v.to_int()
        }
      _ => return Err(self.error("expected integer OFFSET"))
    }
  }
  let scalar_aggregate = match projection {
    CountAll
    | CountColumn(_)
    | SumColumn(_)
    | AvgColumn(_)
    | MinColumn(_)
    | MaxColumn(_)
    | AggregateColumns(_)
    | AliasedProjection(_, _) => true
    _ => false
  }
  if scalar_aggregate && order.length() > 0 {
    return Err(self.error("ORDER BY is not supported with scalar aggregates"))
  }
  Ok(Select(projection, name, filter, order, limit, offset))
}

///|
fn Parser::update(self : Parser) -> Result[Statement, SqlError] {
  let name = match self.identifier() {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  match self.expect_keyword("SET") {
    Err(problem) => return Err(problem)
    Ok(_) => ()
  }
  let assignments : Array[(String, Value)] = []
  while true {
    let column = match self.identifier() {
      Ok(value) => value
      Err(problem) => return Err(problem)
    }
    match self.expect_symbol("=") {
      Err(problem) => return Err(problem)
      Ok(_) => ()
    }
    let value = match self.value() {
      Ok(value) => value
      Err(problem) => return Err(problem)
    }
    assignments.push((column, value))
    if !self.take_symbol(",") {
      break
    }
  }
  match self.where_clause() {
    Ok(filter) => Ok(Update(name, assignments, filter))
    Err(problem) => Err(problem)
  }
}

///|
fn Parser::delete(self : Parser) -> Result[Statement, SqlError] {
  match self.expect_keyword("FROM") {
    Err(problem) => return Err(problem)
    Ok(_) => ()
  }
  let name = match self.identifier() {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  match self.where_clause() {
    Ok(filter) => Ok(Delete(name, filter))
    Err(problem) => Err(problem)
  }
}

///|
fn Parser::drop_table(self : Parser) -> Result[Statement, SqlError] {
  match self.expect_keyword("TABLE") {
    Err(problem) => return Err(problem)
    Ok(_) => ()
  }
  let if_exists = if self.take_keyword("IF") {
    match self.expect_keyword("EXISTS") {
      Err(problem) => return Err(problem)
      Ok(_) => ()
    }
    true
  } else {
    false
  }
  match self.identifier() {
    Ok(name) =>
      Ok(if if_exists { DropTableIfExists(name) } else { DropTable(name) })
    Err(problem) => Err(problem)
  }
}

///|
pub fn parse(sql : String) -> Result[Statement, SqlError] {
  let tokens = match lex(sql) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let p : Parser = { tokens, pos: 0 }
  if tokens.length() >= 6 && tokens[0].kind == Keyword("CREATE") {
    for token in tokens {
      match token.kind {
        Identifier("BLOB") =>
          return Err({
            message: "expected INTEGER, TEXT, or REAL",
            line: token.line,
            column: token.column,
          })
        _ => ()
      }
    }
  }
  let parsed = if p.take_keyword("CREATE") {
    p.create()
  } else if p.take_keyword("ALTER") {
    p.alter_table()
  } else if p.take_keyword("INSERT") {
    p.insert()
  } else if p.take_keyword("SELECT") {
    p.select()
  } else if p.take_keyword("UPDATE") {
    p.update()
  } else if p.take_keyword("DELETE") {
    p.delete()
  } else if p.take_keyword("DROP") {
    p.drop_table()
  } else {
    return Err(p.error("expected SQL statement"))
  }
  let statement = match parsed {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  ignore(p.take_symbol(";"))
  match p.peek().kind {
    Eof => Ok(statement)
    _ => Err(p.error("unexpected token after statement"))
  }
}

///|
pub fn debug_ast(sql : String) -> Result[String, SqlError] {
  parse(sql).map(outline_statement)
}
