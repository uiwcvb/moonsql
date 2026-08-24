///|
pub enum BinaryOp {
  Eq
  Ne
  Lt
  Gt
  Le
  Ge
  Is
  IsNot
  Like
  NotLike
  And
  Or
} derive(Eq, Debug)

///|
pub enum Expr {
  Literal(Value)
  ColumnRef(String)
  Binary(Expr, BinaryOp, Expr)
  InList(Expr, Array[Expr], Bool)
  Between(Expr, Expr, Expr, Bool)
  NotExpr(Expr)
} derive(Eq, Debug)

///|
pub struct OrderSpec {
  column : String
  descending : Bool
} derive(Eq, Debug)

///|
pub(all) struct ProjectionColumn {
  name : String
  output_name : String?
} derive(Eq, Debug)

///|
pub enum Projection {
  AllColumns
  NamedColumns(Array[ProjectionColumn])
  DistinctAllColumns
  DistinctNamedColumns(Array[ProjectionColumn])
  CountAll
  CountColumn(String)
  SumColumn(String)
  AvgColumn(String)
  MinColumn(String)
  MaxColumn(String)
  AggregateColumns(Array[Projection])
  AliasedProjection(Projection, String)
} derive(Eq, Debug)

///|
pub enum Statement {
  CreateTable(String, Array[Column])
  CreateTableIfNotExists(String, Array[Column])
  AlterTableAddColumn(String, Column)
  AlterTableDropColumn(String, String)
  AlterTableRename(String, String)
  AlterTableRenameColumn(String, String, String)
  Insert(String, Array[Array[Value]])
  InsertColumns(String, Array[String], Array[Array[Value]])
  Select(Projection, String, Expr?, Array[OrderSpec], Int?, Int)
  Update(String, Array[(String, Value)], Expr?)
  Delete(String, Expr?)
  DropTable(String)
  DropTableIfExists(String)
} derive(Eq, Debug)
