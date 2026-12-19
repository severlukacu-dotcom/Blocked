# QCShield cho iOS

[![Build QCShield IPA](https://github.com/severlukacu-dotcom/Blocked/actions/workflows/qcshield.yml/badge.svg)](https://github.com/severlukacu-dotcom/Blocked/actions/workflows/qcshield.yml)

QCShield dùng VPN cục bộ để lọc một nhóm truy vấn DNS trên iPhone và iPad chạy iOS/iPadOS 16 trở lên. Ứng dụng có giao diện tiếng Việt. Mặc định 11 tên miền đều được chọn, bộ lọc tắt và không tự kết nối.

**Cân nhắc trước khi bật.** Thông báo đẩy, ứng dụng Tìm, đăng nhập Tài khoản Apple, đồng bộ iCloud, thiết lập hoặc cập nhật thiết bị có thể bị gián đoạn. Tránh thử trên thiết bị đang cần nhận thông báo quan trọng. VPN khác có thể bị ngắt khi bật QCShield.

## Lấy bản build

1. Mở [GitHub Actions](https://github.com/severlukacu-dotcom/Blocked/actions/workflows/qcshield.yml) khi đã đăng nhập GitHub. Chọn lần chạy có dấu tích xanh, hoặc bấm **Run workflow** trên nhánh `main`. Để trống tùy chọn ký nếu chưa có chứng chỉ.
2. Tải **QCShield-unsigned** trong **Artifacts** rồi giải nén. Gói có IPA, tệp SHA-256 và tệp quyền dùng chung cho hai target. Artifact được lưu 14 ngày.
3. **IPA chưa ký không cài trực tiếp được trên iPhone thông thường.** Cả ứng dụng và phần mở rộng phải được ký bằng hồ sơ hợp lệ có quyền **Network Extensions → Packet Tunnel**. Nếu công cụ ký lại làm mất tiện ích hoặc quyền này, bộ lọc sẽ không chạy.

## Cài và sử dụng

Cách thử trên thiết bị cá nhân bằng Xcode là mở [QCShield.xcodeproj](QCShield/QCShield.xcodeproj), đặt `QC_BUNDLE_ID` của project thành mã riêng, chọn cùng một Apple Developer Team cho hai target, bật ký tự động và kiểm tra quyền Packet Tunnel trên cả hai. Chọn iPhone và chạy scheme **QCShield**. Nếu dùng bản Development, bật Chế độ nhà phát triển khi iOS yêu cầu.

1. Chọn tên miền rồi nhấn **Bật bộ lọc**. Xem cảnh báo và cho phép iOS thêm cấu hình VPN.
2. Tùy chọn **Chặn cả tên miền con** mặc định tắt. Nếu bật, một mục đang chọn có thể bao gồm nhiều tên khác. Ví dụ, `icloud.com` bao gồm cả `www.icloud.com`. Bỏ chọn tên cha trước nếu muốn lọc riêng từng tên con.
3. Nhấn **Tắt bộ lọc** trước khi sửa. Nếu mất kết nối, tắt VPN trong Cài đặt, sau đó mở lại ứng dụng bị ảnh hưởng. Nút **Gỡ cấu hình VPN QCShield** chỉ xóa cấu hình của app này.

Danh sách gốc nằm trong [domains.txt](QCShield/Shared/domains.txt). Có thể thay đổi lựa chọn trong app và lưu khi bật.

| Nhóm | Tên miền |
| --- | --- |
| Thông báo | `push.apple.com`, `api.push.apple.com`, `api.development.push.apple.com` |
| Tìm | `fmipmobile.icloud.com`, `fmip.icloud.com` |
| Tài khoản và iCloud | `identity.apple.com`, `setup.icloud.com`, `appleid.apple.com`, `icloud.com` |
| Dịch vụ khác | `gs.apple.com`, `ax.init.itunes.apple.com` |

## Cách lọc và quyền riêng tư

- `NEPacketTunnelProvider` chỉ khai báo tuyến IPv4 `192.0.2.53/32` tới DNS ảo. `NEDNSSettings.matchDomains` giới hạn truy vấn theo các miền được chọn. Không có tuyến mặc định hay máy chủ VPN từ xa.
- Tên khớp trả về `NXDOMAIN` ngay trên thiết bị. Mã so khớp không phân biệt chữ hoa và chữ thường, có kiểm tra ranh giới nhãn DNS.
- iOS có thể gửi cả truy vấn của miền con cho DNS ảo. Khi chỉ chặn chính xác, tên con **được phép** trong phạm vi này được phân giải qua [DNS over HTTPS của Cloudflare](https://developers.cloudflare.com/1.1.1.1/encryption/dns-over-https/make-api-requests/dns-wireformat/). Cloudflare có thể thấy địa chỉ IP và tên con đó. App không lưu lịch sử truy vấn. Lỗi phân giải trả về `SERVFAIL`.
- Bộ lọc xử lý truy vấn DNS thông thường qua UDP/IPv4, gồm bản ghi A, AAAA và HTTPS. Chưa hỗ trợ DNS qua TCP, gói phân mảnh và phản hồi DoH trên 4.068 byte. Lưu lượng dùng IP trực tiếp, bộ nhớ đệm, kết nối đã mở, DNS riêng và một số dịch vụ hệ thống có thể không đi qua bộ lọc. Trạng thái VPN không xác nhận dịch vụ Apple đã bị ngắt.
- Đây là bản thử nghiệm trên thiết bị. Apple có [giới hạn về cách dùng Packet Tunnel](https://developer.apple.com/documentation/technotes/tn3120-expected-use-cases-for-network-extension-packet-tunnel-providers). Cần thử trên iPhone thực tế với phiên bản iOS đang dùng.

## Ký IPA tùy chọn bằng GitHub Actions

**Nên dùng repo riêng tư khi ký.** Hồ sơ nhúng trong IPA đã ký có thể chứa UDID của thiết bị được đăng ký. Người có quyền tải artifact cũng có thể xem hồ sơ đó. Không commit chứng chỉ, khóa riêng, mật khẩu hoặc hồ sơ vào Git.

Tạo hai App ID tường minh với cùng Team và quyền Packet Tunnel. ID ứng dụng mặc định là `com.quocchien.QCShield`, ID tiện ích là `com.quocchien.QCShield.Tunnel`. Để đổi, đặt biến Actions `QC_BUNDLE_ID` bằng ID app của bạn. Tiện ích tự thêm hậu tố `.Tunnel`.

Tạo hai provisioning profile cùng loại Development hoặc Ad Hoc, cùng chứng chỉ và có UDID của iPhone cần cài. Trong **Settings → Secrets and variables → Actions**, thêm bốn repository secrets.

| Secret | Giá trị |
| --- | --- |
| `IOS_P12_BASE64` | Chứng chỉ ký kèm khóa riêng xuất thành P12, mã hóa Base64 |
| `IOS_P12_PASSWORD` | Mật khẩu của P12 |
| `IOS_APP_PROFILE_BASE64` | Hồ sơ của app, mã hóa Base64 |
| `IOS_TUNNEL_PROFILE_BASE64` | Hồ sơ của tiện ích, mã hóa Base64 |

Trên macOS, dùng `base64 < file.p12 | tr -d '\n' | pbcopy` để sao chép Base64, thay tên tệp tương ứng cho từng hồ sơ. Giữ các giá trị trong GitHub Secrets.

Mở **Actions → Build QCShield IPA → Run workflow**, tích **Sign for registered devices with Apple profiles**. Workflow xác minh mã gói, hạn hồ sơ, Team, chứng chỉ, thiết bị chung và quyền Packet Tunnel. Tiện ích được ký trước, sau đó đến app. Tải **QCShield-signed** khi hoàn tất. Không dùng quy trình này để phát hành App Store.

## Kiểm tra

Chạy từ thư mục gốc với Python 3 và trình biên dịch C. Kiểm thử dùng gói tin tự tạo, không kết nối dịch vụ Apple.

```bash
python3 QCShield/Tests/test_dns.py
```

Trên máy Mac có Xcode, có thể build cục bộ bằng các lệnh sau.

```bash
bash QCShield/ci/build.sh
bash QCShield/ci/package.sh
```

Kết quả nằm trong `QCShield/build/output/`. Trên iPhone thử nghiệm, kiểm tra một tên có thể phân giải trước khi bật, so sánh với một tên không thuộc danh sách và thử lại sau khi tắt. Dùng trình phân giải của hệ thống. Thử cả Wi-Fi và mạng di động, chờ bộ nhớ đệm hết hạn khi cần.

Tham khảo [DNS phân tách của Apple](https://developer.apple.com/documentation/networkextension/nednssettings/matchdomains), [quyền Packet Tunnel](https://developer.apple.com/documentation/networkextension/nepackettunnelprovider), [hồ sơ ký](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles) và [máy chủ mà dịch vụ Apple sử dụng](https://support.apple.com/vi-vn/101555).
