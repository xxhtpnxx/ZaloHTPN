"""Nâng cấp dữ liệu v0.1 lên v0.2 bằng đúng SQL trong Sources/HTStore.m."""
import pathlib, re, sqlite3
src = (pathlib.Path(__file__).parent.parent / "Sources/HTStore.m").read_text()
def sql(name):
    body = re.search(name + r" =\n(.*?\");\n", src, re.S).group(1)
    return "".join(re.findall(r'"(.*)"', body))
v1, v2, v3, v4 = sql("kSchemaV1"), sql("kSchemaV2"), sql("kSchemaV3"), sql("kSchemaV4")
for old in (True, False):
    db = sqlite3.connect(":memory:")
    if old:
        db.executescript(v1)
        db.execute("INSERT INTO customers(name,phone,address,note,label,created,updated) VALUES('Lan','0912','HN','x',2,1,1)")
    db.executescript(v1 + v2)
    assert db.execute("PRAGMA user_version").fetchone()[0] == 2
    assert db.execute("SELECT count(*) FROM labels").fetchone()[0] == 5
    if old:
        assert db.execute("SELECT c.name,l.name,thread_key FROM customers c JOIN labels l ON l.id=c.label").fetchall() == [("Lan", "Đã chốt", "")]
    db.execute("UPDATE customers SET thread_title='Lan'")
    db.executescript(v3)  # máy đang ở v0.2/v0.3 chỉ chạy bước này
    assert db.execute("PRAGMA user_version").fetchone()[0] == 3
    if old:
        assert db.execute("SELECT name,thread_title,thread_link FROM customers").fetchall() == [("Lan", "Lan", "")]
    db.executescript(v4)
    assert db.execute("PRAGMA user_version").fetchone()[0] == 4
    # Hai câu lệnh lưu khách phải khớp với bảng mới.
    ins, upd = (re.search(r'"(' + k + r' customers[^;]*?)"\s*\n\s*"(.*?)"', src).groups() for k in ("INSERT INTO", "UPDATE"))
    db.execute("".join(ins), ("A", "1", "ad", "n", 0, "k", "t", 5.0, 4.0, "1:9", "a.jpg"))
    rid = db.execute("SELECT last_insert_rowid()").fetchone()[0]
    db.execute("".join(upd), ("B", "2", "ad", "n", 1, "k2", "t2", 6.0, rid, "2:8", "b.jpg"))
    assert db.execute("SELECT name,thread_key,thread_title,updated,created,thread_link,avatar FROM customers WHERE id=?", (rid,)).fetchone() == ("B", "k2", "t2", 6.0, 4.0, "2:8", "b.jpg")
    db.execute("INSERT INTO labels(name,rgb) VALUES('Khách sỉ',1)")
    assert db.execute("SELECT max(id) FROM labels").fetchone()[0] == 5
print("OK")
