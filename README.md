# QCShield cho iOS

[![Build QCShield IPA](https://github.com/severlukacu-dotcom/Blocked/actions/workflows/qcshield.yml/badge.svg)](https://github.com/severlukacu-dotcom/Blocked/actions/workflows/qcshield.yml)

QCShield dùng VPN cục bộ để lọc một nhóm truy vấn DNS trên iPhone và iPad chạy iOS/iPadOS 16 trở lên. Ứng dụng có giao diện tiếng Việt. Màn hình chính có một công tắc **Block My iPhone** cho toàn bộ nhóm. Bộ lọc mặc định tắt và không tự kết nối.

**Cân nhắc trước khi bật.** Thông báo đẩy, ứng dụng Tìm, đăng nhập Tài khoản Apple, đồng bộ iCloud, Chuyển tiếp bảo mật, thiết lập hoặc cập nhật thiết bị có thể bị gián đoạn. Tránh thử trên thiết bị đang cần nhận thông báo quan trọng. VPN khác có thể bị ngắt khi bật QCShield.

## Lấy bản build

1. Mở [GitHub Actions](https://github.com/severlukacu-dotcom/Blocked/actions/workflows/qcshield.yml) khi đã đăng nhập GitHub. Chọn lần chạy có dấu tích xanh, hoặc bấm **Run workflow** trên nhánh `main`. Để trống tùy chọn ký nếu chưa có chứng chỉ.
2. Tải **QCShield-unsigned** trong **Artifacts** rồi giải nén. Gói có IPA, tệp SHA-256 và tệp quyền dùng chung cho hai target. Artifact được lưu 14 ngày.
3. **IPA chưa ký không cài trực tiếp được trên iPhone thông thường.** Cả ứng dụng và phần mở rộng phải được ký bằng hồ sơ hợp lệ có quyền **Network Extensions → Packet Tunnel**. Nếu công cụ ký lại làm mất tiện ích hoặc quyền này, bộ lọc sẽ không chạy.

## Cài và sử dụng

Cách thử trên thiết bị cá nhân bằng Xcode là mở [QCShield.xcodeproj](QCShield/QCShield.xcodeproj), đặt `QC_BUNDLE_ID` của project thành mã riêng, chọn cùng một Apple Developer Team cho hai target, bật ký tự động và kiểm tra quyền Packet Tunnel trên cả hai. Chọn iPhone và chạy scheme **QCShield**. Nếu dùng bản Development, bật Chế độ nhà phát triển khi iOS yêu cầu.

1. Nếu nâng cấp từ 1.0 hoặc 1.1, tắt VPN cũ. Mở QCShield, bật **Block My iPhone**, chọn thời lượng, đọc cảnh báo và xác nhận. Lần đầu cần cho phép iOS thêm cấu hình VPN.
2. Bộ lọc chặn cả 11 tên miền lẫn miền con của chúng. Màn hình chính vẫn chỉ có một công tắc. Bộ đếm thể hiện số phản hồi chặn được chuyển cho iOS trong phiên hiện tại.
3. Mở **ⓘ → Kiểm tra DNS** để thử bộ lọc. Ứng dụng yêu cầu iOS phân giải một tên miền con ngẫu nhiên và đối chiếu với phản hồi do tiện ích gửi. Phép thử không mở trang web và không cộng vào bộ đếm. Nếu DNS đi ngoài VPN, máy chủ DNS của mạng có thể nhận tên thử.
4. Để dừng, tắt công tắc hoặc tắt VPN trong Cài đặt. Nếu cần, mở **ⓘ → Gỡ cấu hình VPN QCShield** sau khi ngắt kết nối.

Danh sách tên miền không hiện trong giao diện. Phần mở rộng VPN đọc dữ liệu từ tài nguyên đi kèm. Danh sách vẫn có thể đọc được trong mã nguồn và gói IPA.

## Hẹn giờ tự tắt trong bản 1.3

Khi bật công tắc, bạn có thể chọn **15 phút**, **30 phút**, **60 phút** hoặc **Không hẹn giờ**. Mỗi lần bật mặc định chọn **Không hẹn giờ**. Thời lượng chỉ áp dụng cho phiên vừa bật từ QCShield. Nếu bật VPN trực tiếp từ Cài đặt thì không có hẹn giờ.

Thời gian bắt đầu tính khi VPN kết nối. Màn hình chính hiển thị thời gian còn lại và mục **ⓘ** hiển thị giờ dự kiến kết thúc. Để dừng sớm, tắt công tắc. Tiện ích VPN quản lý hẹn giờ độc lập với màn hình ứng dụng. Nếu iOS tạm dừng tiện ích khi máy ngủ, tiện ích kiểm tra lại hạn khi thức dậy. Thay đổi giờ hệ thống có thể ảnh hưởng thời điểm kết thúc.

## Khi VPN đã bật nhưng dịch vụ vẫn hoạt động

| Kết quả | Ý nghĩa và bước kiểm tra |
| --- | --- |
| Chưa ghi nhận truy vấn bị chặn | Chưa có truy vấn khớp được tiện ích phản hồi trong phiên này. Chạy kiểm tra DNS để thử một truy vấn mới. |
| Tiện ích chưa xác nhận | Tắt công tắc, bật lại trong QCShield và kiểm tra xem thiết bị có VPN hoặc cấu hình DNS khác đang hoạt động không. |
| Phép thử thành công | Đường DNS dùng cho truy vấn thử hoạt động. Kết quả này không xác nhận mọi kết nối của iOS đều đi qua bộ lọc. |
| Bộ đếm tăng nhưng ứng dụng vẫn chạy | Kết nối cũ, bộ nhớ đệm, máy chủ ngoài phạm vi hoặc đường mạng khác vẫn có thể hoạt động. |

Lọc DNS không tắt tính năng Tìm và không ngắt kết nối đã mở. [Thông báo đẩy của Apple](https://support.apple.com/en-us/102266) có thể dùng kết nối duy trì liên tục. Xem thêm [các nhóm máy chủ Apple](https://support.apple.com/vi-vn/101555).

## Cách lọc và quyền riêng tư

- `NEPacketTunnelProvider` chỉ khai báo tuyến IPv4 `192.0.2.53/32` tới DNS ảo. `NEDNSSettings.matchDomains` giới hạn truy vấn theo các miền trong nhóm. Các miền nằm dưới cùng một miền cha chỉ cần một quy tắc định tuyến.
- Tên khớp được trả về `NXDOMAIN` ngay trên thiết bị. Quy tắc so khớp không phân biệt hoa thường và kiểm tra ranh giới nhãn. Tên ngoài phạm vi tiếp tục dùng DNS thông thường của iOS. Nếu một truy vấn ngoài phạm vi đến nhầm DNS ảo, tiện ích trả về `REFUSED`.
- Bản 1.2 bỏ chuyển tiếp DNS qua Cloudflare. Tiện ích chỉ giữ bộ đếm phiên và dữ liệu cho phép thử gần nhất trong bộ nhớ. Không ghi nhật ký các tên miền được truy vấn.
- Bộ lọc xử lý DNS thông thường qua UDP/IPv4, kể cả bản ghi A, AAAA, SVCB và HTTPS. Chưa hỗ trợ DNS qua TCP hoặc gói phân mảnh. IP trực tiếp, DNS riêng và một số dịch vụ hệ thống có thể không đi qua bộ lọc.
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

Trên máy Mac có Xcode, quy trình build còn kiểm tra 168 trường hợp với cùng mã Swift và C được sử dụng trong tiện ích, bao gồm tên gốc, tên miền con và tên gần giống. Để build cục bộ, chạy các lệnh sau.

```bash
bash QCShield/ci/build.sh
bash QCShield/ci/package.sh
```

Kết quả nằm trong `QCShield/build/output/`. Trên iPhone thử nghiệm, kiểm tra một tên có thể phân giải trước khi bật, so sánh với một tên không thuộc danh sách và thử lại sau khi tắt. Dùng trình phân giải của hệ thống. Thử cả Wi-Fi và mạng di động, chờ bộ nhớ đệm hết hạn khi cần.

Tham khảo [DNS phân tách của Apple](https://developer.apple.com/documentation/networkextension/nednssettings/matchdomains), [quyền Packet Tunnel](https://developer.apple.com/documentation/networkextension/nepackettunnelprovider), [hồ sơ ký](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles) và [máy chủ mà dịch vụ Apple sử dụng](https://support.apple.com/vi-vn/101555).
