"""Kiểm tra các regex trong Sources/HTParser.m (đọc thẳng từ mã nguồn)."""
import pathlib, re, unicodedata
src = (pathlib.Path(__file__).parent.parent / "Sources/HTParser.m").read_text()
P = {k: re.compile(v.replace("\\\\", "\\"), re.A)
     for k, v in re.findall(r'\*const (k\w+) = @"(.*)";', src)}

def fold(s):
    s = unicodedata.normalize("NFD", s.lower().replace("đ", "d"))
    return "".join(c for c in s if not unicodedata.combining(c))

def phones(s):
    out = []
    for m in P["kPhone"].finditer(s):
        d = re.sub(r"\D", "", m.group())
        out.append("0" + d[2:] if d.startswith("84") else d)
    return out

def score(s):
    f = fold(s)
    return 2*len(P["kStrong"].findall(f)) + len(P["kWeak"].findall(f)) + bool(P["kHouse"].search(f))

for s, want in [
    ("sđt 0912345678", ["0912345678"]), ("0912.345.678", ["0912345678"]),
    ("+84 912 345 678", ["0912345678"]), ("84912345678", ["0912345678"]),
    ("0912 345 678 hoặc 0387654321", ["0912345678", "0387654321"]),
    ("024 3825 1234", ["02438251234"]), ("giá 1500000", []),
    ("stk 0071000912345", []), ("STK 109123456789", []), ("091234567", []),
]:
    assert phones(s) == want, (s, phones(s))

for s in ["12/5 Nguyễn Trãi, phường 7, quận 5, TPHCM", "45 Lê Lợi, P.3, Q.1",
          "thôn Đông, xã Tân Lập, huyện Đan Phượng, Hà Nội", "số 8 ngõ 12 Cầu Giấy hà nội",
          "123 le loi q1 hcm"]:
    assert score(s) >= 3, (s, score(s))
for s in ["Cho mình lấy 2 cái áo size L nhé", "Bao nhiêu tiền vậy shop", "ship xa không ạ",
          "mình ở hà nội", "Còn hàng không bạn, mình cần gấp", "lấy 1 kg đường nhé"]:
    assert score(s) < 3, (s, score(s))
for s in ["Tên: Lan", "tên khách: Lan", "Người nhận - Lan", "Họ và tên: Lan"]:
    assert P["kNamePrefix"].search(fold(s)), s
for s in ["Địa chỉ: 1 Lê Lợi", "đc: 1 Lê Lợi", "Đ/c: 1", "địa chỉ nhận hàng: 1"]:
    assert P["kAddressPrefix"].search(fold(s)), s
print("OK")
