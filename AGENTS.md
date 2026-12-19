# LineryBooks project checks

## Bắt đầu phiên làm việc

- Mỗi phiên làm việc mới trong dự án phải mở cổng thử địa phương `http://localhost:5174/` trong trình duyệt trước khi bắt đầu chỉnh giao diện.
- Kiểm tra cổng `5174` đã chạy chưa; nếu chưa, chạy `npm run dev:enhanced` từ thư mục dự án rồi mở trang thử. Nếu đã chạy thì dùng lại, không khởi tạo thêm máy chủ trùng cổng.
- Giữ trang thử mở trong suốt phiên để có thể kiểm tra giao diện thật sau khi sửa. Khi yêu cầu liên quan một màn cụ thể, mở trực tiếp đường dẫn màn đó.
- Quy tắc khởi động này cũng được ghi trong [INSTRUCTIONS.md](INSTRUCTIONS.md).

## Language and terminology

- When responding in Vietnamese, explain every English word, technical term, acronym, or product/process jargon in Vietnamese in parentheses at its first use. Prefer the Vietnamese term when one is clear; keep exact code identifiers, filenames, commands, URLs, and API names unchanged when they must remain exact.

## Excel and catalog data import

- Treat every Excel import as UTF-8 data validation work, not only a copy operation.
- After importing, scan all text fields for mojibake (ký tự bị sai bảng mã, such as `â`, `Ã`, or `Â`) and replacement characters (`�`).
- Verify Vietnamese diacritics and punctuation in titles, creator names, descriptions, categories, and notes against the source workbook before release.
- Confirm the imported row count, required fields, relationships, and the rendered text in the storefront and admin screens.
- Keep the source workbook and the normalized import output in the same encoding, and record any intentional character normalization in the migration or import log.
- A failed encoding or font check blocks deployment; repair the data at the import/database source rather than masking it with CSS.
