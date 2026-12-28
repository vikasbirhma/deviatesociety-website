// Makes the PDF receipt for one payment, in the patron's own browser. Laid out like the receipt Razorpay emails after a payment.
// The PDF library and the fonts load only when someone asks for a receipt.
const COMPANY = {
  name: 'H3i Technologies Private Limited', gstin: '07AAFCH4801E1ZZ', cin: 'U74999DL2020PTC371242', email: 'simeen@deviatesociety.com',
  address: 'Second Floor, 44, Backery Portion, Regal Building, Sansad Marg, Central Delhi, Delhi, India - 110001',
};
const LIBRARY = 'https://cdn.jsdelivr.net/npm/jspdf@4.2.1/dist/jspdf.umd.min.js';
const LIBRARY_HASH = 'sha384-qovJwSBbRDPP5cEjCp8S0UP66wrvnjaa60XMOGzTNanrThcrGfXfnZkvgY8N1KT3'; // changes with the version
const INK = '#1f1a22', GREY = '#5f5866', RED = '#b01c38';
const LEFT = 52, RIGHT = 543, MIDDLE = 297.5; // in points, on an A4 page of 595 × 842

const loadLibrary = () => window.jspdf ? Promise.resolve() : new Promise((done, failed) => {
  const s = Object.assign(document.createElement('script'), { src: LIBRARY, integrity: LIBRARY_HASH, crossOrigin: 'anonymous', onload: done });
  s.onerror = () => { s.remove(); failed(new Error('The PDF library did not load')); };
  document.head.append(s);
});
async function font(name) {
  const r = await fetch(`./fonts/receipt-${name}.ttf`);
  if (!r.ok) throw new Error('A receipt font did not load');
  let s = ''; for (const b of new Uint8Array(await r.arrayBuffer())) s += String.fromCharCode(b);
  return btoa(s);
}
let loading; // kept for the next receipt, unless it failed
const load = () => loading ||= Promise.all([font('regular'), font('semibold'), font('logo'), loadLibrary()]).catch(e => { loading = null; throw e; });

const money = n => '₹ ' + Number(n).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const day = d => new Date(d).toLocaleDateString('en-IN', { timeZone: 'Asia/Kolkata', day: 'numeric', month: 'short', year: 'numeric' });

// payment: a row of commission_payments. email: the patron's login, which is the email they paid with.
export async function downloadReceipt(payment, email) {
  const [regular, semibold, logo] = await load();
  const doc = new window.jspdf.jsPDF({ unit: 'pt', format: 'a4', compress: true });
  for (const [name, data] of Object.entries({ regular, semibold, logo })) {
    doc.addFileToVFS(name + '.ttf', data);
    doc.addFont(name + '.ttf', name, 'normal');
  }
  // Writes one piece of text and returns the height it took. With a width, long text goes on to more lines.
  const write = (text, x, y, { size = 10, face = 'regular', color = INK, align = 'left', width } = {}) => {
    doc.setFont(face, 'normal').setFontSize(size).setTextColor(color);
    const has = c => doc.getFont().metadata.characterToGlyph(c.codePointAt(0));
    if (![...text].every(has)) return picture(text, x, y, size, color, width);
    const lines = width ? doc.splitTextToSize(text, width) : [text];
    doc.text(lines, x, y, { align, lineHeightFactor: 1.4 });
    return lines.length * size * 1.4;
  };
  // A name in a script the font doesn't have, such as Hindi, is drawn with the device's own fonts.
  const picture = (text, x, y, size, color, width = 230) => {
    const c = document.createElement('canvas'), g = c.getContext('2d'), k = 4, style = `${size * k}px Inter, system-ui, sans-serif`;
    g.font = style;
    const w = Math.ceil(g.measureText(text).width) + 2 * k;
    c.width = w; c.height = size * k * 2;
    g.font = style; g.fillStyle = color; g.fillText(text, 0, size * k * 1.4);
    const fit = Math.min(1, width / (w / k));
    doc.addImage(c.toDataURL('image/png'), 'PNG', x, y - size * 1.4 * fit, w / k * fit, size * 2 * fit);
    return size * 1.4;
  };
  const small = { size: 8, face: 'semibold', color: GREY };

  doc.setProperties({ title: `Payment receipt ${payment.payment_id}`, author: COMPANY.name });
  write(COMPANY.name, LEFT, 66, { size: 13, face: 'semibold' });
  write(`GSTIN - ${COMPANY.gstin}`, LEFT, 84, { size: 9 });
  write(`CIN - ${COMPANY.cin}`, LEFT, 97, { size: 9 });
  write('Deviate Society', RIGHT, 69, { size: 22, face: 'logo', align: 'right' });
  write('Paid through Razorpay', RIGHT, 84, { size: 8, color: GREY, align: 'right' });

  write('Payment Receipt', LEFT, 151, { size: 13, face: 'semibold' });
  const beside = LEFT + doc.getTextWidth('Payment Receipt') + 8;
  write(`Transaction Reference: ${payment.payment_id}`, beside, 151, { color: GREY });
  write('This is a payment receipt for your transaction on Join Deviate Society', LEFT, 168, { size: 9 });

  write('AMOUNT PAID', LEFT, 206, small);
  write(money(payment.amount_inr), LEFT + 68, 208, { size: 13, face: 'semibold' });
  doc.setDrawColor(RED).setLineWidth(1.2).line(LEFT, 211, LEFT + 13, 211);

  write('PAID ON', MIDDLE, 245, small);
  write(day(payment.payment_date), MIDDLE, 260);
  write('ISSUED TO', LEFT, 245, small);
  let y = 260;
  for (const line of [email, payment.payer_phone]) if (line) y += write(line, LEFT, y, { width: 230 });
  if (payment.payer_name) {
    write('Full Name', LEFT, y + 13, small);
    y += 28 + write(payment.payer_name, LEFT, y + 28, { width: 230 });
  }

  y = Math.max(y + 20, 357);
  doc.setFillColor('#f1efef').rect(28, y, 539, 19, 'F');
  const columns = [395, 449, RIGHT], row = (cells, at, look) => {
    write(cells[0], LEFT, at, look);
    cells.slice(1).forEach((c, i) => write(c, columns[i], at, { ...look, align: 'right' }));
  };
  row(['DESCRIPTION', 'UNIT PRICE', 'QTY', 'AMOUNT'], y + 12.5, { ...small, size: 7.5 });
  row([`${payment.commission_name} commission`, money(payment.amount_inr), '1', money(payment.amount_inr)], y + 39, { size: 9 });
  write('Total', 386, y + 80, { size: 12, face: 'semibold', align: 'right' });
  write(money(payment.amount_inr), RIGHT, y + 80, { size: 12, face: 'semibold', align: 'right' });
  write('Amount Paid', 386, y + 103, { size: 9, color: RED, align: 'right' });
  write(money(payment.amount_inr), RIGHT, y + 103, { size: 9, color: RED, align: 'right' });
  write(`Thank you for becoming a patron of ${payment.commission_name}!`, LEFT, y + 180, { size: 9 });

  doc.setFillColor('#f8f6f6').rect(28, 757, 539, 42, 'F');
  write(COMPANY.name, MIDDLE, 771, { ...small, size: 8.5, align: 'center' });
  write(COMPANY.email, MIDDLE, 781.5, { size: 7, color: GREY, align: 'center' });
  write(COMPANY.address, MIDDLE, 791.5, { size: 7, color: GREY, align: 'center' });
  doc.save(`Deviate Society receipt ${payment.payment_id}.pdf`);
}
