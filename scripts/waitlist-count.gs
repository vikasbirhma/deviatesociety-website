/**
 * Waitlist counter for deviatesociety.com
 * Returns ONLY the number of sign-ups, never names or emails.
 *
 * Setup (5 minutes):
 * 1. Open the Google Sheet that Tally writes to.
 * 2. Extensions > Apps Script. Delete what's there and paste this file.
 * 3. Deploy > New deployment > type "Web app".
 *    Execute as: Me. Who has access: Anyone. Click Deploy and allow access.
 * 4. Copy the Web app URL (ends in /exec) and send it to Claude.
 */
const SHEET_NAME = ''; // leave '' to use the first tab, or type the tab's name

function doGet() {
  const book = SpreadsheetApp.getActiveSpreadsheet();
  const sheet = SHEET_NAME ? book.getSheetByName(SHEET_NAME) : book.getSheets()[0];
  const count = Math.max(sheet.getLastRow() - 1, 0); // minus the header row
  return ContentService
    .createTextOutput(JSON.stringify({ count: count }))
    .setMimeType(ContentService.MimeType.JSON);
}
