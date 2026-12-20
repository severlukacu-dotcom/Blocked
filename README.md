# QCShield cho iOS

[![Build QCShield IPA](https://github.com/severlukacu-dotcom/Blocked/actions/workflows/qcshield.yml/badge.svg)](https://github.com/severlukacu-dotcom/Blocked/actions/workflows/qcshield.yml)

QCShield dùng VPN cục bộ để lọc một nhóm truy vấn DNS trên iPhone và iPad chạy iOS/iPadOS 16 trở lên. Ứng dụng có giao diện tiếng Việt. Bản 2.1 tính thời hạn riêng cho từng thiết bị và hỗ trợ tối đa 10.000 máy trên một key. Ứng dụng không còn hẹn giờ tự tắt. Bộ lọc mặc định tắt và không tự kết nối.

**Cân nhắc trước khi bật Block My iPhone.** Thông báo đẩy, ứng dụng Tìm, đăng nhập Tài khoản Apple, đồng bộ iCloud, Chuyển tiếp bảo mật, thiết lập hoặc cập nhật thiết bị có thể bị gián đoạn. Tránh thử trên thiết bị đang cần nhận thông báo quan trọng. VPN khác có thể bị ngắt khi bật QCShield.

## Chặn quảng cáo và chống theo dõi trong bản 2.1

1. Chọn **Chặn quảng cáo** để lọc 80 tên miền quảng cáo ở Việt Nam và quốc tế. Có thể bật riêng **Chống theo dõi** để lọc 20 tên miền đo lường. Hai bộ lọc mặc định tắt, dùng được không cần key, kể cả khi key hết hạn.
2. Nhấn nút nguồn và xác nhận bật VPN. Nếu đã kết nối, chọn **Áp dụng thay đổi**. Khi cập nhật từ bản cũ, hãy tắt VPN một lần và bật lại trong QCShield.
3. Chạm tên bộ lọc để tìm tên miền hoặc dán URL. Bỏ chọn một dòng để loại tên miền đó cùng các miền con khỏi bộ lọc. Mở **Chỉ xem ngoại lệ** để kiểm tra hoặc khôi phục. Muốn tắt toàn bộ, dùng công tắc chính. Bản sao lưu nhóm cá nhân không thay đổi các lựa chọn này.
4. Vào **Công cụ** để tra cứu nhóm nào vẫn chặn một tên miền, kiểm tra DNS và xem số truy vấn bị chặn trong phiên theo ba mục Quảng cáo, Theo dõi và Khác. Truy vấn khớp cả bộ lọc có sẵn và nhóm cá nhân chỉ được tính một lần, ưu tiên bộ lọc có sẵn.

Danh sách trong [PrivacyFilters.swift](QCShield/Shared/PrivacyFilters.swift) được đóng gói cùng ứng dụng. Một số tên miền Việt Nam được đối chiếu với [hostsVN](https://github.com/bigdargon/hostsVN) và [ABPVN](https://github.com/abpvn/abpvn). Ứng dụng không tải danh sách từ mạng. [Lọc DNS không thể phân biệt quảng cáo với video nếu dùng chung tên miền](https://adguard.com/en/support/adguard-mini-android/about/about_the_settings/video_browser/youtube_hard_to_block.html). Bộ đếm ghi số phản hồi DNS chặn thành công, mỗi lượt hiển thị quảng cáo có thể phát sinh nhiều truy vấn.

## Key kích hoạt trong bản 1.9

**Trên iPhone**. Chọn **Block My iPhone**, dán mã QC- do quản trị viên cấp rồi nhấn **Kích hoạt** khi có mạng. Kiểm tra thời điểm kích hoạt và hết hạn của máy này rồi bật bộ lọc. Các nhóm cá nhân vẫn dùng được khi chưa có key. Khi cập nhật từ 1.7, tắt VPN và nhấn **Cập nhật thiết bị** nếu đang giữ phiên cũ.

**Mỗi thiết bị một đồng hồ**. Thời hạn bắt đầu từ lần kích hoạt đầu tiên của chính UID đó trên key. Ví dụ với key 10 giờ, máy A kích hoạt lúc 8 giờ và hết hạn lúc 18 giờ. Máy B kích hoạt lúc 11 giờ và hết hạn lúc 21 giờ. Cài lại máy A lúc 11 giờ và nhập lại key với UID cũ thì còn 7 giờ. Gỡ app, tắt máy hoặc tắt VPN đều không dừng đồng hồ. Key đã thu hồi hoặc UID hết hạn không tự hoạt động lại. Máy đã được cấp hạn trước khi nâng cấp giữ mốc cũ. Quản trị viên có thể điều chỉnh riêng từng máy.

**UID và dữ liệu gửi đi**. QCShield hiển thị mẫu máy, phiên bản hệ điều hành và UID trước khi đăng ký. UID gồm 24 ký tự lấy từ giá trị băm của mã ngẫu nhiên trong Keychain. Máy chủ lưu thông tin đăng ký, thời hạn, lịch sử kích hoạt và lần xác thực gần nhất. Khi xác thực định kỳ, ứng dụng chỉ gửi mã phiên. Dữ liệu này không xác định chính xác lúc mở hay đóng app. QCShield không gửi tên cá nhân của iPhone, số sê-ri, IMEI hoặc danh sách DNS. Bản sao nhóm không chứa key, UID hoặc mã phiên. Nếu mất dữ liệu Keychain hoặc ký bằng định danh khác, UID có thể thay đổi. Kiểm tra UID với quản trị viên trước khi đăng ký lại.

**Quản trị**. Mở [trang quản trị QCShield](https://qcshield-quocchien.chi-n-su-4894.chatgpt.site) bằng tài khoản chủ sở hữu. Nhấn **Tạo key mới**. Chọn 1–100 key mỗi lần, tên gợi nhớ, thời hạn và giới hạn 1–10.000 máy mỗi key. Sao chép hoặc tải ngay các mã mới vì mã đầy đủ chỉ hiện khi cấp. Giữ tệp riêng tư. Tìm theo tên, sáu ký tự cuối, UID hoặc mẫu máy. Trang quản trị hiển thị giờ Việt Nam.

| Thao tác | Tác dụng |
| --- | --- |
| Thiết bị | Xem từng UID, hạn còn lại, lần xác thực gần nhất và lịch sử kích hoạt. Khóa vẫn giữ chỗ. Gỡ máy ngắt phiên và giải phóng chỗ. UID đã dùng giữ hạn gốc khi đăng ký lại. |
| Giới hạn thiết bị | Điều chỉnh số máy trong khoảng 1–10.000. Gỡ bớt máy trước nếu cần giảm xuống dưới số máy đang đăng ký. |
| Gia hạn | Cộng vào hạn đang còn hoặc tính từ hiện tại nếu đã hết. Có thể điều chỉnh riêng một máy. |
| Đặt lại thời hạn | Thay thời lượng, có thể rút ngắn hạn. Chọn đúng phạm vi trước khi lưu. |
| Thu hồi / mở lại | Ngừng hoặc cho phép sử dụng lại. Thời gian vẫn trôi. |
| Cấp lại key | Vô hiệu hóa mã và phiên cũ. Sao chép mã mới và gửi riêng cho người được phép. |
| Xóa vĩnh viễn | Xóa key cùng dữ liệu đăng ký và lịch sử, không thể hoàn tác. |

## Bộ đếm và kết nối trong bản 1.9.1

Khi cập nhật, tắt VPN cũ một lần và bật lại từ QCShield để nạp tiện ích mới. Cần ký cả hai thành phần với quyền Packet Tunnel. Không cần thêm App Group.

- **Đã chặn** hiển thị 0 khi tắt. Khi kết nối, số này đếm các phản hồi chặn đã gửi thành công trong phiên hiện tại. Truy vấn thử, tên miền ngoài phạm vi và phản hồi gửi thất bại không tăng số đếm. Vào **Công cụ → Đọc lại bộ đếm** để đồng bộ thủ công và xem lần đọc thành công gần nhất.
- Trong lúc chờ phản hồi, ứng dụng giữ số đã đọc gần nhất của phiên hoặc báo đang chờ nếu chưa nhận được dữ liệu. Ứng dụng thử lại và tải lại thông tin phiên khi cần. Đổi phiên sẽ xóa số cũ.
- VPN xác thực key khi khởi động và khoảng mỗi phút. Khi máy thức dậy, tiện ích yêu cầu xác thực lại. Sau tối đa 180 giây từ lần thành công gần nhất, nhóm cần key tạm dừng nếu chưa xác thực được. Khi xác thực lại thành công, tiện ích tự khôi phục nhóm trong cùng phiên. Các nhóm cá nhân và bộ lọc không cần key đã áp dụng vẫn tiếp tục hoạt động.
- Khi key thật sự hết hạn, bị khóa hoặc thu hồi, tiện ích dừng nhóm cần key. Nếu không còn quy tắc, VPN vẫn kết nối và QCShield báo tạm dừng lọc. Lúc này ứng dụng không chặn DNS. Sau khi gia hạn, chọn **Kiểm tra lại** rồi áp dụng thay đổi từ ứng dụng. Có thể tắt VPN thủ công bất kỳ lúc nào.
- Bản này không bật kết nối theo yêu cầu. Nếu iOS kết thúc tiện ích, người dùng tắt VPN hoặc chuyển sang VPN khác, hãy mở QCShield để kết nối lại.

Khóa áp dụng cho nhóm có sẵn trên bản ứng dụng này. Người dùng vẫn được tạo quy tắc riêng. Mã nguồn công khai và bản IPA có thể ký lại, nên cơ chế này không ngăn được việc sửa mã nguồn, biên dịch lại hoặc dùng bản cũ.

## Lấy bản build

1. Mở [GitHub Actions](https://github.com/severlukacu-dotcom/Blocked/actions/workflows/qcshield.yml) khi đã đăng nhập GitHub. Chọn lần chạy có dấu tích xanh, hoặc bấm **Run workflow** trên nhánh `main`. Để trống tùy chọn ký nếu chưa có chứng chỉ.
2. Tải **QCShield-unsigned** trong **Artifacts** rồi giải nén. Gói có IPA, tệp SHA-256 và tệp quyền dùng chung cho hai target. Artifact được lưu 14 ngày.
3. **IPA chưa ký không cài trực tiếp được trên iPhone thông thường.** Cả ứng dụng và phần mở rộng phải được ký bằng hồ sơ hợp lệ có quyền **Network Extensions → Packet Tunnel**. Nếu công cụ ký lại làm mất tiện ích hoặc quyền này, bộ lọc sẽ không chạy.

## Cài và sử dụng

Cách thử trên thiết bị cá nhân bằng Xcode là mở [QCShield.xcodeproj](QCShield/QCShield.xcodeproj), đặt `QC_BUNDLE_ID` của project thành mã riêng, chọn cùng một Apple Developer Team cho hai target, bật ký tự động và kiểm tra quyền Packet Tunnel trên cả hai. Chọn iPhone và chạy scheme **QCShield**. Nếu dùng bản Development, bật Chế độ nhà phát triển khi iOS yêu cầu.

1. Mở **QCShield**. Nhóm **Block My iPhone** dùng một công tắc để chọn 11 tên miền gốc và miền con của chúng. Danh sách gốc được ẩn trong giao diện. Không thể sửa từng quy tắc mặc định. Để chỉ chặn danh sách riêng, tắt nhóm mặc định.
2. Nhấn **Tạo nhóm** để đặt tên và chọn biểu tượng. Nhấn **Thêm tên miền** để dán một hoặc nhiều tên miền hoặc URL vào nhóm tự tạo hoặc tạo nhóm ngay khi thêm. Khi chưa có nhóm riêng, ứng dụng gợi ý tên **Cá nhân**. Mỗi mục một dòng hoặc ngăn bằng dấu phẩy hay chấm phẩy. Kiểm tra phần xem trước trước khi lưu.
3. Ứng dụng chỉ lưu tên máy chủ, bỏ đường dẫn và lọc trùng trong cùng một nhóm. Không dùng IP, địa chỉ có mật khẩu hoặc ký tự đại diện khác ngoài tiền tố `*.`. Chặn miền cha sẽ chặn cả miền con. Bỏ chọn một miền con sẽ không loại trừ nó nếu quy tắc cha vẫn bật.
4. Tìm theo tên nhóm hoặc tên miền. Nhấn tên nhóm để mở hoặc thu gọn, nút **…** để đổi tên nhóm, chọn hàng loạt, sửa hay xóa. Mục **Công cụ → Tra cứu quy tắc** cho biết tên miền có khớp danh sách đang chọn hay không. Việc tra cứu này diễn ra trên máy.
5. Nhấn nút nguồn để bật bộ lọc. Xác nhận cảnh báo và cho phép quyền VPN khi iOS yêu cầu. Nếu VPN đang bật, nhấn **Áp dụng thay đổi** sau khi chỉnh sửa để kết nối lại với danh sách mới. Nếu bỏ chọn hết, hãy tắt VPN. Với nhóm cần key, hãy khởi chạy VPN từ QCShield để cấp phiên hợp lệ.
6. Mở biểu tượng điều chỉnh ở góc trên bên phải để **Kiểm tra DNS**, xem tổng phản hồi chặn hoặc gỡ cấu hình VPN sau khi tắt. Kiểm tra DNS dùng tên miền con ngẫu nhiên thuộc danh sách đang áp dụng. Nếu truy vấn đi ngoài VPN, máy chủ DNS của mạng có thể nhận tên thử.

Danh sách nhóm và lựa chọn được lưu trong thư mục ứng dụng trên thiết bị. Chỉ các tên miền đang chọn được chuyển vào cấu hình VPN. Thao tác gỡ cấu hình VPN không xóa các nhóm. Nâng cấp từ 1.2 hoặc 1.3 có thể cần tắt rồi bật lại VPN trong QCShield.

## Quản lý nhóm cá nhân trong bản 1.6

- **Chọn nhiều tên miền**. Nhấn **…** cạnh tên nhóm riêng rồi chọn **Chọn nhiều tên miền**. Tìm kiếm nếu cần và đánh dấu các dòng để chuyển, sao chép hoặc xóa. Dấu chọn trong màn hình này chỉ dùng cho thao tác đang làm. Khi lọc, nút **Chọn kết quả** thêm các mục đang hiển thị vào lựa chọn. Nút **Bỏ chọn** phía trên xóa toàn bộ lựa chọn.
- **Chuyển và sao chép**. Chọn nhóm đích hoặc tạo nhóm mới. Mục trùng ở nhóm đích được bỏ qua và vẫn nằm tại nhóm nguồn. Mỗi tên miền giữ trạng thái bật tắt riêng. Nhóm mới có trạng thái giống nhóm nguồn. Nếu chuyển sang nhóm đã có, trạng thái của nhóm đích quyết định quy tắc có hiệu lực hay không.
- **Hoàn tác**. Dùng nút hoàn tác ngay sau khi xóa hoặc mũi tên ở góc trên màn hình chính. Có thể lần lượt lùi 10 thay đổi gần nhất của các nhóm cá nhân, kể cả khôi phục. Lịch sử chỉ nằm trong bộ nhớ và mất khi tiến trình ứng dụng kết thúc. Công tắc **Block My iPhone** và cấu hình VPN đã áp dụng giữ nguyên.
- **Sao lưu**. Vào **Công cụ → Sao lưu và khôi phục → Lưu bản sao vào Tệp**. Tệp JSON chứa tên, biểu tượng, tên miền và trạng thái của các nhóm cá nhân. Nhóm mặc định, dữ liệu VPN và lịch sử hoàn tác được loại khỏi bản sao. Tệp không mã hóa, hãy lưu tại nơi riêng tư. Giới hạn mỗi tệp là 4 MiB và 1.000 nhóm.
- **Khôi phục từ Tệp**. Chọn tệp JSON của QCShield và mở từng nhóm để xem trước. **Gộp danh sách** thêm nhóm và tên miền còn thiếu, giữ trạng thái hiện tại của các mục trùng trong nhóm cùng tên. **Thay thế** cần xác nhận và chỉ thay toàn bộ nhóm cá nhân. Tệp không hợp lệ bị từ chối trước khi lưu.
- Khi VPN đang chạy, kiểm tra lại các nhóm rồi nhấn **Áp dụng thay đổi** nếu xuất hiện. Cài đè từ 1.5 giữ nguyên định dạng dữ liệu nhóm trên máy.

## Nâng cấp từ 1.4

Cài đè với cùng mã ứng dụng và cùng tài khoản ký để giữ dữ liệu trên máy. Nhóm mặc định cũ chuyển thành **Block My iPhone**. Các tên miền riêng đã thêm vào nhóm cũ được chuyển sang **Tên miền bổ sung**. Nhóm tự tạo vẫn có thể đổi tên, thêm, sửa, xóa và chọn từng tên miền. Khi bạn đã tắt hoặc xóa nhóm mặc định, bản mới không tự kích hoạt lại.

Nếu trước đây chỉ chọn một phần nhóm mặc định, lựa chọn đó vẫn có hiệu lực đến khi tắt và bật lại công tắc nhóm. Khi bật lại, cả 11 tên miền được chọn. Nếu VPN đang chạy, nhấn **Áp dụng thay đổi** để kết nối lại. Ẩn danh sách là thay đổi ở giao diện. Mã nguồn và tài nguyên trong IPA vẫn chứa các quy tắc DNS.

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
- Ứng dụng không chuyển tiếp truy vấn đến máy chủ DNS bên ngoài. Tiện ích chỉ giữ bộ đếm phiên và dữ liệu cho phép thử gần nhất trong bộ nhớ. Không ghi nhật ký các tên miền được truy vấn.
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

Quy trình cũng kiểm thử tệp sao lưu, gộp, thay thế, xử lý trùng, chọn nhiều và hoàn tác. GitHub Actions thử mở màn hình chính, chọn nhiều và sao lưu trên trình giả lập iPhone, chụp giao diện sáng và tối trong artifact **QCShield-Preview** khi có trình giả lập phù hợp. Bản giả lập dùng chữ ký cục bộ của Xcode và kiểm tra ghi, cập nhật, đọc lại Keychain. Bước này không kiểm tra kết nối VPN thật.

Kết quả nằm trong `QCShield/build/output/`. Trên iPhone thử nghiệm, kiểm tra một tên có thể phân giải trước khi bật, so sánh với một tên không thuộc danh sách và thử lại sau khi tắt. Dùng trình phân giải của hệ thống. Thử cả Wi-Fi và mạng di động, chờ bộ nhớ đệm hết hạn khi cần.

Tham khảo [DNS phân tách của Apple](https://developer.apple.com/documentation/networkextension/nednssettings/matchdomains), [quyền Packet Tunnel](https://developer.apple.com/documentation/networkextension/nepackettunnelprovider), [hồ sơ ký](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles) và [máy chủ mà dịch vụ Apple sử dụng](https://support.apple.com/vi-vn/101555).
