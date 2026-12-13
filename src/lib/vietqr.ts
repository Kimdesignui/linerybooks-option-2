import QRCode from 'qrcode'

const tlv = (id: string, value: string) => `${id}${String(value.length).padStart(2, '0')}${value}`

function crc16(payload: string): string {
  let crc = 0xffff
  for (const byte of new TextEncoder().encode(payload)) {
    crc ^= byte << 8
    for (let bit = 0; bit < 8; bit += 1) crc = crc & 0x8000 ? (crc << 1) ^ 0x1021 : crc << 1
    crc &= 0xffff
  }
  return crc.toString(16).toUpperCase().padStart(4, '0')
}

export function createVietQrPayload(input: { bankBin: string; accountNumber: string; amountVnd?: number; transferNote?: string }): string {
  const account = input.accountNumber.replace(/\s/g, '')
  const bankBin = input.bankBin.replace(/\s/g, '')
  const amount = input.amountVnd ? String(Math.round(input.amountVnd)) : ''
  const note = (input.transferNote ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/gi, (letter) => letter === 'Đ' ? 'D' : 'd').replace(/[^a-zA-Z0-9 ._-]/g, '').trim().slice(0, 25)
  if (!/^\d{6}$/.test(bankBin) || !/^\d{6,19}$/.test(account) || (amount && (!Number.isSafeInteger(Number(amount)) || Number(amount) <= 0))) throw new Error('Thông tin tài khoản, mã ngân hàng hoặc số tiền tạo QR không hợp lệ.')

  const beneficiary = tlv('00', bankBin) + tlv('01', account)
  const merchantAccount = tlv('00', 'A000000727') + tlv('01', beneficiary) + tlv('02', 'QRIBFTTA')
  const additionalData = note ? tlv('62', tlv('08', note)) : ''
  const payload = tlv('00', '01') + tlv('01', amount ? '12' : '11') + tlv('38', merchantAccount) + tlv('53', '704') + (amount ? tlv('54', amount) : '') + tlv('58', 'VN') + additionalData + '6304'
  return payload + crc16(payload)
}

export function renderVietQr(payload: string): Promise<string> {
  return QRCode.toDataURL(payload, { errorCorrectionLevel: 'M', margin: 2, width: 320, color: { dark: '#111111', light: '#ffffff' } })
}
