///|
fn storage_error(message : String) -> SqlError {
  { message: "storage error: " + message, line: 1, column: 1 }
}

///|
fn temporary_database_path(path : String) -> String {
  path + ".tmp"
}

///|
fn backup_database_path(path : String) -> String {
  path + ".bak"
}

///|
fn read_checked_database(path : String) -> Result[Map[String, Table], String] {
  let bytes = @fs.read_file_to_bytes(path) catch {
    _ => return Err("unable to read database file")
  }
  if bytes.length() == 0 {
    return Err("database file is empty")
  }
  decode_database(bytes)
}

///|
fn write_checked_database(
  path : String,
  bytes : Bytes,
) -> Result[Unit, SqlError] {
  @fs.write_bytes_to_file(path, bytes) catch {
    _ => return Err(storage_error("unable to write " + path))
  }
  match read_checked_database(path) {
    Ok(_) => Ok(())
    Err(message) =>
      Err(storage_error("verification failed for " + path + ": " + message))
  }
}

///|
/// Encode the current catalog, schemas, B+Tree nodes, and rows into the exact
/// checksummed 4096-byte page image used on disk. A WASM or browser host can
/// persist these bytes in IndexedDB or another host-provided store.
pub fn Connection::snapshot(self : Connection) -> Result[Bytes, SqlError] {
  if self.closed {
    return Err({ message: "connection is closed", line: 1, column: 1 })
  }
  match self.storage_error {
    Some(message) => return Err(storage_error(message))
    None => ()
  }
  match encode_database(self.tables) {
    Ok(bytes) => Ok(bytes)
    Err(message) => Err(storage_error(message))
  }
}

///|
/// Open an in-memory connection from a page image previously returned by
/// `snapshot`. Decoding validates page alignment, headers, links, and checksums.
pub fn open_snapshot(image : Bytes) -> Result[Connection, SqlError] {
  match decode_database(image) {
    Err(message) => Err(storage_error(message))
    Ok(tables) =>
      Ok({
        path: ":memory:",
        tables,
        closed: false,
        dirty: false,
        storage_error: None,
        recovery_source: None,
      })
  }
}

///|
/// Whether successful mutations have not yet been flushed to the backing file.
pub fn Connection::needs_flush(self : Connection) -> Bool {
  self.dirty
}

///|
/// Reports whether `open` recovered a valid generation from a reserved
/// `.tmp` or `.bak` sidecar. A successful flush clears this notice.
pub fn Connection::recovery_source(self : Connection) -> String? {
  self.recovery_source
}

///|
/// Persist pending changes now and return write failures to the caller. This is
/// an explicit durability boundary, not a transaction or WAL commit. `:memory:`
/// connections simply mark the current state clean; use `snapshot` to export it.
pub fn Connection::flush(self : Connection) -> Result[Unit, SqlError] {
  if self.closed {
    return Err({ message: "connection is closed", line: 1, column: 1 })
  }
  match self.storage_error {
    Some(message) => return Err(storage_error(message))
    None => ()
  }
  if !self.dirty {
    return Ok(())
  }
  if self.path == ":memory:" {
    self.dirty = false
    return Ok(())
  }
  let bytes = match self.snapshot() {
    Ok(bytes) => bytes
    Err(problem) => return Err(problem)
  }
  let temporary = temporary_database_path(self.path)
  let backup = backup_database_path(self.path)
  // The temporary image must itself pass the complete pager decoder before any
  // currently valid generation is touched.
  match write_checked_database(temporary, bytes) {
    Err(problem) => return Err(problem)
    Ok(_) => ()
  }
  // Preserve the last valid primary generation. A corrupt primary is never
  // allowed to overwrite an already valid backup.
  if @fs.path_exists(self.path) {
    match read_checked_database(self.path) {
      Ok(_) => {
        let previous = @fs.read_file_to_bytes(self.path) catch {
          _ => return Err(storage_error("unable to read primary for backup"))
        }
        match write_checked_database(backup, previous) {
          Err(problem) => return Err(problem)
          Ok(_) => ()
        }
      }
      Err(_) => ()
    }
  }
  match write_checked_database(self.path, bytes) {
    Err(problem) => return Err(problem)
    Ok(_) => ()
  }
  // Cleanup is best-effort: a valid leftover temporary image is safe and will
  // be preferred on the next open. It is always a fully decoded generation.
  if @fs.path_exists(temporary) {
    @fs.remove_file(temporary) catch {
      _ => ()
    }
  }
  self.dirty = false
  self.recovery_source = None
  Ok(())
}
