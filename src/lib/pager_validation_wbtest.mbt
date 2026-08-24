///|
test "inspect empty superblock" {
  let bytes = encode_database(Map([])).unwrap()
  let header = inspect_superblock(bytes).unwrap()
  assert_eq(header.version, 3)
  assert_eq(header.page_size, 4096)
  assert_eq(header.page_count, 2)
  assert_eq(header.catalog_page, 1)
}

///|
test "validate empty image" {
  let result = validate_page_image(encode_database(Map([])).unwrap())
  assert_true(result.valid)
  assert_eq(result.pages_checked, 2)
  assert_eq(result.warnings.length(), 1)
}

///|
test "validate fixture image" {
  let db = fixture()
  let bytes = encode_database(db.tables).unwrap()
  let result = validate_page_image(bytes)
  assert_true(result.valid)
  assert_eq(result.errors.length(), 0)
}

///|
test "superblock rejects short input" {
  assert_true(inspect_superblock(Bytes::new(10)) is Err(_))
}

///|
test "validator rejects short input" {
  let result = validate_page_image(Bytes::new(10))
  assert_false(result.valid)
}

///|
test "validator rejects bad magic" {
  let data = encode_database(Map([])).unwrap().to_array()
  data[0] = (0 : Int).to_byte()
  assert_false(validate_page_image(Bytes::from_array(data)).valid)
}

///|
test "validator rejects bad version" {
  let data = encode_database(Map([])).unwrap().to_array()
  data[8] = (1 : Int).to_byte()
  assert_false(validate_page_image(Bytes::from_array(data)).valid)
}

///|
test "validator rejects bad page size" {
  let data = encode_database(Map([])).unwrap().to_array()
  data[10] = (1 : Int).to_byte()
  assert_false(validate_page_image(Bytes::from_array(data)).valid)
}

///|
test "validator rejects bad catalog pointer" {
  let data = encode_database(Map([])).unwrap().to_array()
  data[16] = (99 : Int).to_byte()
  assert_false(validate_page_image(Bytes::from_array(data)).valid)
}

///|
test "validator rejects unknown page kind" {
  let data = encode_database(Map([])).unwrap().to_array()
  data[PAGE_SIZE] = (99 : Int).to_byte()
  assert_false(validate_page_image(Bytes::from_array(data)).valid)
}

///|
test "free list begins empty" {
  let free = FreeList::new()
  assert_eq(free.length(), 0)
  assert_eq(free.allocate(), None)
}

///|
test "free list release allocate" {
  let free = FreeList::new()
  assert_true(free.release(4) is Ok(_))
  assert_eq(free.length(), 1)
  assert_eq(free.allocate(), Some(4))
  assert_eq(free.length(), 0)
}

///|
test "free list allocates ascending" {
  let free = FreeList::new()
  ignore(free.release(9))
  ignore(free.release(3))
  ignore(free.release(7))
  assert_eq(free.allocate(), Some(3))
  assert_eq(free.allocate(), Some(7))
  assert_eq(free.allocate(), Some(9))
}

///|
test "free list rejects reserved page zero" {
  let free = FreeList::new()
  assert_true(free.release(0) is Err(_))
}

///|
test "free list rejects reserved catalog" {
  let free = FreeList::new()
  assert_true(free.release(1) is Err(_))
}

///|
test "free list rejects duplicate" {
  let free = FreeList::new()
  ignore(free.release(3))
  assert_true(free.release(3) is Err(_))
}

///|
test "free list contains" {
  let free = FreeList::new()
  ignore(free.release(8))
  assert_true(free.contains(8))
  assert_false(free.contains(9))
}

///|
test "free list snapshot independent" {
  let free = FreeList::new()
  ignore(free.release(8))
  let snapshot = free.snapshot()
  ignore(free.allocate())
  assert_eq(snapshot, [8])
}

///|
test "build free list from live pages" {
  let free = build_free_list(8, [0, 1, 2, 5])
  assert_eq(free.snapshot(), [3, 4, 6, 7])
}

///|
test "collect live empty database" {
  let bytes = encode_database(Map([])).unwrap()
  assert_eq(collect_live_pages(bytes).unwrap(), [0, 1])
}

///|
test "collect live fixture" {
  let db = fixture()
  let bytes = encode_database(db.tables).unwrap()
  assert_eq(collect_live_pages(bytes).unwrap(), [0, 1, 2])
}

///|
test "no orphan pages in empty database" {
  let bytes = encode_database(Map([])).unwrap()
  assert_eq(detect_orphan_pages(bytes).unwrap(), [])
}

///|
test "no orphan pages in fixture" {
  let db = fixture()
  let bytes = encode_database(db.tables).unwrap()
  assert_eq(detect_orphan_pages(bytes).unwrap(), [])
}

///|
test "no orphan pages in multi leaf database" {
  let tables : Map[String, Table] = Map([])
  let tree = BTree::new()
  let payload = "abcdefghijabcdefghijabcdefghijabcdefghijabcdefghij"
  for i = 0; i < 1000; i = i + 1 {
    ignore(tree.append([Integer(i.to_int64()), Text(payload)]))
  }
  tables["large"] = {
    columns: [
      {
        name: "id",
        data_type: IntegerType,
        nullable: true,
        unique: false,
        default_value: None,
      },
      {
        name: "payload",
        data_type: TextType,
        nullable: true,
        unique: false,
        default_value: None,
      },
    ],
    rows: tree,
  }
  let bytes = encode_database(tables).unwrap()
  assert_true(validate_page_image(bytes).valid)
  assert_eq(detect_orphan_pages(bytes).unwrap(), [])
}

///|
test "physical page count grows with rows" {
  let small = fixture()
  let small_pages = encode_database(small.tables).unwrap().length() / PAGE_SIZE
  let tables : Map[String, Table] = Map([])
  let tree = BTree::new()
  for i = 0; i < 1000; i = i + 1 {
    ignore(tree.append([Integer(i.to_int64()), Text("payload")]))
  }
  tables["large"] = {
    columns: [
      {
        name: "id",
        data_type: IntegerType,
        nullable: true,
        unique: false,
        default_value: None,
      },
      {
        name: "payload",
        data_type: TextType,
        nullable: true,
        unique: false,
        default_value: None,
      },
    ],
    rows: tree,
  }
  let large_pages = encode_database(tables).unwrap().length() / PAGE_SIZE
  assert_true(large_pages > small_pages)
}

///|
test "checksum detects single corrupted byte" {
  let bytes = encode_database(fixture().tables).unwrap().to_array()
  let flipped = (bytes[100].to_int() ^ 0xFF).to_byte()
  bytes[100] = flipped
  assert_false(validate_page_image(Bytes::from_array(bytes)).valid)
}

///|
test "checksum rejects bit flip in leaf data" {
  let bytes = encode_database(fixture().tables).unwrap().to_array()
  let leaf_byte = PAGE_SIZE * 2 + 50
  bytes[leaf_byte] = (bytes[leaf_byte].to_int() ^ 0x01).to_byte()
  assert_false(validate_page_image(Bytes::from_array(bytes)).valid)
}

///|
test "checksum accepts untouched image" {
  let bytes = encode_database(fixture().tables).unwrap()
  assert_true(validate_page_image(bytes).valid)
}

///|
test "checksum rejects truncated tail" {
  let bytes = encode_database(fixture().tables).unwrap().to_array()
  let n = bytes.length()
  let cut = Bytes::makei(n - 2, fn(i) { bytes[i] })
  assert_true(decode_database(cut) is Err(_))
}

///|
test "checksum rejects zeroed superblock tail" {
  let bytes = encode_database(fixture().tables).unwrap().to_array()
  bytes[PAGE_SIZE - 1] = (0 : Int).to_byte()
  bytes[PAGE_SIZE - 2] = (0 : Int).to_byte()
  assert_true(decode_database(Bytes::from_array(bytes)) is Err(_))
}

///|
test "recovery rejects bit flips across pages" {
  let bytes = encode_database(fixture().tables).unwrap().to_array()
  for page = 0; page < bytes.length() / PAGE_SIZE; page = page + 1 {
    let damaged = bytes.copy()
    let at = page * PAGE_SIZE + 64
    damaged[at] = (damaged[at].to_int() ^ 0x10).to_byte()
    assert_true(decode_database(Bytes::from_array(damaged)) is Err(_))
  }
}

///|
test "open reports checksum failure from disk" {
  let bytes = encode_database(fixture().tables).unwrap()
  let tmp = "/tmp/moonsql-crash-" + "fixed" + ".mdb"
  @fs.write_bytes_to_file(tmp, bytes) catch {
    _ => fail("write failed")
  }
  let damaged = @fs.read_file_to_bytes(tmp) catch { _ => fail("read failed") }
  let arr = damaged.to_array()
  arr[100] = (arr[100].to_int() ^ 0x40).to_byte()
  @fs.write_bytes_to_file(tmp, Bytes::from_array(arr)) catch {
    _ => fail("write failed")
  }
  let db = open(tmp)
  assert_true(db.storage_error is Some(_))
  // ponytail: /tmp residue is harmless; @fs.remove is async-only
}
