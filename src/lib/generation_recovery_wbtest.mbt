///|
fn cleanup_generation_files(path : String) -> Unit {
  for
    candidate in [
      path,
      temporary_database_path(path),
      backup_database_path(path),
    ] {
    if @fs.path_exists(candidate) {
      @fs.remove_file(candidate) catch {
        _ => ()
      }
    }
  }
}

///|
fn corrupt_generation(path : String) -> Unit raise {
  let bytes = @fs.read_file_to_bytes(path)
  let damaged = bytes.to_array()
  damaged[100] = (damaged[100].to_int() ^ 0x40).to_byte()
  @fs.write_bytes_to_file(path, Bytes::from_array(damaged))
}

///|
test "backup generation recovers a torn primary" {
  let path = "/tmp/moonsql-generation-backup.mdb"
  cleanup_generation_files(path)
  let db = open(path)
  ignore(db.execute("CREATE TABLE durable (id INTEGER)"))
  ignore(db.execute("INSERT INTO durable VALUES (1)"))
  db.flush().unwrap()
  ignore(db.execute("INSERT INTO durable VALUES (2)"))
  db.flush().unwrap()
  db.close_checked().unwrap()
  assert_true(@fs.path_exists(backup_database_path(path)))
  corrupt_generation(path)
  let recovered = open(path)
  assert_eq(recovered.recovery_source(), Some("backup file"))
  assert_eq(
    recovered.run_line(".recovery"),
    Ok("recovered from backup file; flush required"),
  )
  assert_true(recovered.needs_flush())
  assert_eq(recovered.execute("SELECT * FROM durable").unwrap().rows, [
    [Integer(1L)],
  ])
  recovered.flush().unwrap()
  assert_eq(recovered.recovery_source(), None)
  recovered.close_checked().unwrap()
  let reopened = open(path)
  assert_eq(reopened.recovery_source(), None)
  assert_eq(reopened.run_line(".recovery"), Ok("primary generation"))
  assert_eq(reopened.execute("SELECT * FROM durable").unwrap().rows.length(), 1)
  reopened.close_checked().unwrap()
  cleanup_generation_files(path)
}

///|
test "verified temporary generation wins after interrupted replacement" {
  let path = "/tmp/moonsql-generation-temporary.mdb"
  cleanup_generation_files(path)
  let original = open(path)
  ignore(original.execute("CREATE TABLE durable (id INTEGER)"))
  ignore(original.execute("INSERT INTO durable VALUES (1)"))
  original.flush().unwrap()
  original.close_checked().unwrap()
  let latest = open_snapshot(
    @fs.read_file_to_bytes(path) catch {
      _ => fail("read failed")
    },
  ).unwrap()
  ignore(latest.execute("INSERT INTO durable VALUES (2)"))
  let next_image = latest.snapshot().unwrap()
  @fs.write_bytes_to_file(temporary_database_path(path), next_image) catch {
    _ => fail("write failed")
  }
  let recovered = open(path)
  assert_eq(recovered.recovery_source(), Some("temporary file"))
  assert_eq(
    recovered.execute("SELECT * FROM durable ORDER BY id").unwrap().rows,
    [[Integer(1L)], [Integer(2L)]],
  )
  recovered.flush().unwrap()
  recovered.close_checked().unwrap()
  assert_false(@fs.path_exists(temporary_database_path(path)))
  let reopened = open(path)
  assert_eq(reopened.execute("SELECT * FROM durable").unwrap().rows.length(), 2)
  reopened.close_checked().unwrap()
  cleanup_generation_files(path)
}

///|
test "corrupt temporary sidecar falls back to valid primary" {
  let path = "/tmp/moonsql-generation-stale-temp.mdb"
  cleanup_generation_files(path)
  let db = open(path)
  ignore(db.execute("CREATE TABLE durable (id INTEGER)"))
  ignore(db.execute("INSERT INTO durable VALUES (7)"))
  db.close_checked().unwrap()
  @fs.write_bytes_to_file(
    temporary_database_path(path),
    Bytes::from_array([(1).to_byte(), (2).to_byte()]),
  ) catch {
    _ => fail("write failed")
  }
  let reopened = open(path)
  assert_eq(reopened.recovery_source(), None)
  assert_eq(reopened.execute("SELECT * FROM durable").unwrap().rows, [
    [Integer(7L)],
  ])
  reopened.close_checked().unwrap()
  cleanup_generation_files(path)
}
