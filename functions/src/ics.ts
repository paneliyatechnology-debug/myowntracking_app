export interface IcsPayloadParams {
  uid: string;
  sequence: number;
  method: "REQUEST" | "CANCEL";
  status: "CONFIRMED" | "CANCELLED" | "TENTATIVE";
  title: string;
  description: string;
  location: string;
  organizerName: string;
  organizerEmail: string;
  attendeeName: string;
  attendeeEmail: string;
  startIso: string;
  endIso?: string;
  timezone: string;
}

export function escapeIcsText(input: string): string {
  return input
    .replace(/\\/g, "\\\\")
    .replace(/\r\n|\r|\n/g, "\\n")
    .replace(/;/g, "\\;")
    .replace(/,/g, "\\,");
}

export function escapeHtml(input: string): string {
  return input
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function foldIcsLine(line: string): string {
  if (line.length <= 75) return line;
  const parts: string[] = [];
  let idx = 0;
  while (idx < line.length) {
    const chunkSize = idx === 0 ? 75 : 74;
    const chunk = line.slice(idx, idx + chunkSize);
    parts.push(idx === 0 ? chunk : ` ${chunk}`);
    idx += chunkSize;
  }
  return parts.join("\r\n");
}

function formatUtcIcsDate(date: Date): string {
  const pad = (n: number) => String(n).padStart(2, "0");
  return (
    `${date.getUTCFullYear()}${pad(date.getUTCMonth() + 1)}${pad(date.getUTCDate())}` +
    `T${pad(date.getUTCHours())}${pad(date.getUTCMinutes())}${pad(date.getUTCSeconds())}Z`
  );
}

function formatIcsDateInTz(date: Date, timezone: string): string {
  const safeTz = timezone && timezone.trim() ? timezone.trim() : "UTC";
  if (safeTz === "UTC") return formatUtcIcsDate(date);
  try {
    const fmt = new Intl.DateTimeFormat("en-CA", {
      timeZone: safeTz,
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
      hour12: false,
    });
    const parts = Object.fromEntries(
      fmt.formatToParts(date).map((x) => [x.type, x.value])
    );
    const hh = parts.hour === "24" ? "00" : parts.hour;
    return `${parts.year}${parts.month}${parts.day}T${hh}${parts.minute}${parts.second}`;
  } catch {
    return formatUtcIcsDate(date);
  }
}

export function generateServerIcs(p: IcsPayloadParams): string {
  const start = new Date(p.startIso);
  const safeStart = Number.isNaN(start.getTime()) ? new Date() : start;
  const end = p.endIso ? new Date(p.endIso) : new Date(safeStart.getTime() + 3600000);
  const safeEnd = Number.isNaN(end.getTime()) || end <= safeStart
    ? new Date(safeStart.getTime() + 3600000)
    : end;

  const tz = p.timezone && p.timezone.trim() ? p.timezone.trim() : "UTC";
  const dtStartLine = tz === "UTC"
    ? `DTSTART:${formatUtcIcsDate(safeStart)}`
    : `DTSTART;TZID=${tz}:${formatIcsDateInTz(safeStart, tz)}`;
  const dtEndLine = tz === "UTC"
    ? `DTEND:${formatUtcIcsDate(safeEnd)}`
    : `DTEND;TZID=${tz}:${formatIcsDateInTz(safeEnd, tz)}`;

  const lines = [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    "PRODID:-//SmartMeet//Client Meeting Invitation//EN",
    "CALSCALE:GREGORIAN",
    `METHOD:${p.method}`,
    "BEGIN:VEVENT",
    `UID:${p.uid}`,
    `DTSTAMP:${formatUtcIcsDate(new Date())}`,
    dtStartLine,
    dtEndLine,
    `SEQUENCE:${p.sequence}`,
    `STATUS:${p.status}`,
    `SUMMARY:${escapeIcsText(p.title)}`,
    `DESCRIPTION:${escapeIcsText(p.description)}`,
    `LOCATION:${escapeIcsText(p.location)}`,
    `ORGANIZER;CN=${escapeIcsText(p.organizerName || "SmartMeet")}:mailto:${p.organizerEmail || "noreply@smartmeet.app"}`,
    `ATTENDEE;CN=${escapeIcsText(p.attendeeName)};ROLE=REQ-PARTICIPANT;PARTSTAT=NEEDS-ACTION;RSVP=TRUE:mailto:${p.attendeeEmail}`,
    "END:VEVENT",
    "END:VCALENDAR",
  ];
  return `${lines.map(foldIcsLine).join("\r\n")}\r\n`;
}

export function buildInvitationPlainText(params: {
  actionLabel: string;
  recipientName: string;
  meetingTitle: string;
  businessName: string;
  dateLabel: string;
  timeRangeLabel: string;
  location: string;
  description: string;
  organizerName: string;
  timezone: string;
}): string {
  return [
    `${params.actionLabel}: ${params.meetingTitle}`,
    "",
    `Hello ${params.recipientName},`,
    "",
    `Business: ${params.businessName || "-"}`,
    `Date: ${params.dateLabel}`,
    `Time: ${params.timeRangeLabel} (${params.timezone})`,
    `Location: ${params.location || "To be confirmed"}`,
    `Organizer: ${params.organizerName || "SmartMeet"}`,
    "",
    params.description || "No additional notes.",
    "",
    "An iCalendar (.ics) invitation file is attached.",
  ].join("\n");
}

export function buildInvitationHtml(params: {
  actionLabel: string;
  recipientName: string;
  meetingTitle: string;
  businessName: string;
  dateLabel: string;
  timeRangeLabel: string;
  location: string;
  description: string;
  organizerName: string;
  timezone: string;
  isCancelled: boolean;
  rsvpBaseUrl?: string;
  meetingId: string;
  userId: string;
}): string {
  const safeRecipient = escapeHtml(params.recipientName);
  const safeTitle = escapeHtml(params.meetingTitle);
  const safeBusiness = escapeHtml(params.businessName || "-");
  const safeDate = escapeHtml(params.dateLabel);
  const safeTime = escapeHtml(params.timeRangeLabel);
  const safeLocation = escapeHtml(params.location || "To be confirmed");
  const safeDesc = escapeHtml(params.description || "No additional notes.");
  const safeOrg = escapeHtml(params.organizerName || "SmartMeet User");
  const safeTz = escapeHtml(params.timezone);

  const rsvpButtons =
    !params.isCancelled && params.rsvpBaseUrl
      ? `<div style="margin-top:20px;">
          <a href="${escapeHtml(params.rsvpBaseUrl)}?meetingId=${encodeURIComponent(params.meetingId)}&userId=${encodeURIComponent(params.userId)}&response=accepted"
             style="display:inline-block;background:#252A30;color:#FAF9F6;text-decoration:none;padding:10px 16px;border-radius:8px;font-size:13px;font-weight:600;margin-right:8px;">
            Accept
          </a>
          <a href="${escapeHtml(params.rsvpBaseUrl)}?meetingId=${encodeURIComponent(params.meetingId)}&userId=${encodeURIComponent(params.userId)}&response=declined"
             style="display:inline-block;background:#FAF9F6;color:#252A30;border:1px solid #8495A6;text-decoration:none;padding:10px 16px;border-radius:8px;font-size:13px;font-weight:600;">
            Decline
          </a>
        </div>`
      : "";

  return `<!DOCTYPE html>
<html>
<body style="margin:0;padding:24px;background:#FAF9F6;font-family:Inter,-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;color:#252A30;">
  <div style="max-width:560px;margin:0 auto;background:#FFFFFF;border:1px solid rgba(37,42,48,0.12);border-radius:14px;padding:24px;">
    <p style="margin:0 0 6px;font-size:11px;letter-spacing:0.6px;text-transform:uppercase;color:#8495A6;">
      ${escapeHtml(params.actionLabel)}
    </p>
    <h1 style="margin:0 0 16px;font-size:20px;font-weight:600;color:#252A30;">
      ${safeTitle}
    </h1>
    <p style="margin:0 0 18px;font-size:14px;line-height:1.5;color:#252A30;">
      Hello ${safeRecipient},
    </p>
    <table style="width:100%;border-collapse:collapse;font-size:13px;color:#252A30;">
      <tr><td style="padding:8px 0;color:#8495A6;width:120px;">Business</td><td style="padding:8px 0;font-weight:500;">${safeBusiness}</td></tr>
      <tr><td style="padding:8px 0;color:#8495A6;">Date</td><td style="padding:8px 0;font-weight:500;">${safeDate}</td></tr>
      <tr><td style="padding:8px 0;color:#8495A6;">Time</td><td style="padding:8px 0;font-weight:500;">${safeTime} (${safeTz})</td></tr>
      <tr><td style="padding:8px 0;color:#8495A6;">Location</td><td style="padding:8px 0;font-weight:500;">${safeLocation}</td></tr>
      <tr><td style="padding:8px 0;color:#8495A6;">Organizer</td><td style="padding:8px 0;font-weight:500;">${safeOrg}</td></tr>
    </table>
    <div style="margin-top:16px;padding:12px 14px;background:#FAF9F6;border-radius:10px;font-size:13px;line-height:1.5;color:#252A30;">
      ${safeDesc}
    </div>
    ${rsvpButtons}
    <p style="margin:20px 0 0;font-size:11px;color:#8495A6;">
      An iCalendar (.ics) file is attached so you can add or update this event in Google Calendar, Apple Calendar, or Outlook.
    </p>
  </div>
</body>
</html>`;
}

