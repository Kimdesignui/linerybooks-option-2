insert into public.payment_methods (
  code,
  name,
  description,
  provider,
  sort_order,
  config_json,
  is_active
) values (
  'bank-transfer',
  'Chuyển khoản TPBank · VietQR',
  'Quét VietQR để chuyển đúng số tiền và mã đơn; cửa hàng xác minh giao dịch trước khi xác nhận thanh toán.',
  'TPBank',
  1,
  '{"bankBin":"970423","bankName":"Ngân hàng TMCP Tiên Phong (TPBank)","accountNumber":"10004691852","accountName":"HO KINH DOANH NGO THI PHUONG LINH 99","qrMode":"dynamic","transferNotePrefix":"LINERY"}'::jsonb,
  true
)
on conflict (code) do update set
  name = excluded.name,
  description = excluded.description,
  provider = excluded.provider,
  config_json = coalesce(public.payment_methods.config_json, '{}'::jsonb) || excluded.config_json,
  is_active = true,
  updated_at = now();
