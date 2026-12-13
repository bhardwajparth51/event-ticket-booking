const IST_TIME_ZONE = "Asia/Kolkata";
const DECIMAL_INPUT_PATTERN = /^\d+(?:\.\d{1,2})?$/;

export function formatInr(amount: string): string {
  const trimmed = amount.trim();
  const match = /^(-)?(\d+)(?:\.(\d+))?$/.exec(trimmed);
  if (!match) {
    return `₹${trimmed}`;
  }

  const sign = match[1] ?? "";
  const integerPart = match[2];
  const decimalPart = (match[3] ?? "").padEnd(2, "0").slice(0, 2);

  const groupedInt =
    integerPart.length <= 3
      ? integerPart
      : `${integerPart.slice(0, -3).replace(/\B(?=(\d{2})+(?!\d))/g, ",")},${integerPart.slice(-3)}`;

  return `${sign}₹${groupedInt}.${decimalPart}`;
}

export function formatIndianInteger(value: number): string {
  return new Intl.NumberFormat("en-IN").format(value);
}

export function parseDecimalToPaise(input: string): bigint | null {
  const trimmed = input.trim();
  if (!DECIMAL_INPUT_PATTERN.test(trimmed)) {
    return null;
  }

  const [whole, fraction = ""] = trimmed.split(".");
  return BigInt(whole) * 100n + BigInt(fraction.padEnd(2, "0"));
}

export function formatPaiseToInr(paise: bigint): string {
  const sign = paise < 0n ? "-" : "";
  const abs = paise < 0n ? -paise : paise;
  const digits = abs.toString().padStart(3, "0");
  const whole = digits.slice(0, -2);
  const fraction = digits.slice(-2);
  return formatInr(`${sign}${whole}.${fraction}`);
}

export interface IstDateBlock {
  month: string;
  day: string;
}

export function formatIstDateBlock(isoUtc: string): IstDateBlock {
  const date = new Date(isoUtc);
  const parts = new Intl.DateTimeFormat("en-IN", {
    timeZone: IST_TIME_ZONE,
    day: "numeric",
    month: "short"
  }).formatToParts(date);

  const findPart = (type: Intl.DateTimeFormatPartTypes) =>
    parts.find((part) => part.type === type)?.value ?? "";

  return {
    month: findPart("month").toUpperCase(),
    day: findPart("day")
  };
}

export function formatIstDateTime(isoUtc: string): string {
  const date = new Date(isoUtc);
  const dateText = new Intl.DateTimeFormat("en-IN", {
    timeZone: IST_TIME_ZONE,
    day: "numeric",
    month: "short",
    year: "numeric"
  }).format(date);

  const timeText = new Intl.DateTimeFormat("en-IN", {
    timeZone: IST_TIME_ZONE,
    hour: "numeric",
    minute: "2-digit",
    hour12: true
  })
    .format(date)
    .toUpperCase();

  return `${dateText}, ${timeText} IST`;
}

interface IstWallParts {
  year: number;
  month: number;
  day: number;
  hour: number;
  minute: number;
  second: number;
}

const istWallFormatter = new Intl.DateTimeFormat("en-CA", {
  timeZone: IST_TIME_ZONE,
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
  hour: "2-digit",
  minute: "2-digit",
  second: "2-digit",
  hourCycle: "h23"
});

function getIstWallParts(date: Date): IstWallParts | null {
  const parts = istWallFormatter.formatToParts(date);
  const lookup = Object.fromEntries(parts.map((part) => [part.type, part.value]));
  const year = Number(lookup.year);
  const month = Number(lookup.month);
  const day = Number(lookup.day);
  const hour = Number(lookup.hour);
  const minute = Number(lookup.minute);
  const second = Number(lookup.second);

  if (
    [year, month, day, hour, minute, second].some((value) => Number.isNaN(value))
  ) {
    return null;
  }

  return { year, month, day, hour, minute, second };
}

function padTwo(value: number): string {
  return String(value).padStart(2, "0");
}

export function toIstDateTimeLocalInput(isoUtc: string): string {
  const date = new Date(isoUtc);
  if (Number.isNaN(date.getTime())) {
    return "";
  }

  const parts = getIstWallParts(date);
  if (!parts) {
    return "";
  }

  return `${String(parts.year).padStart(4, "0")}-${padTwo(parts.month)}-${padTwo(parts.day)}T${padTwo(parts.hour)}:${padTwo(parts.minute)}`;
}

const LOCAL_DATETIME_RE =
  /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::(\d{2}))?$/;

export function istInputToUtcIso(localValue: string): string | null {
  const match = LOCAL_DATETIME_RE.exec(localValue.trim());
  if (!match) {
    return null;
  }

  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  const hour = Number(match[4]);
  const minute = Number(match[5]);
  const second = Number(match[6] ?? "0");

  if (month < 1 || month > 12 || day < 1 || day > 31 || hour > 23 || minute > 59 || second > 59) {
    return null;
  }

  const targetWallMs = Date.UTC(year, month - 1, day, hour, minute, second);
  const checkDate = new Date(targetWallMs);
  if (
    checkDate.getUTCFullYear() !== year ||
    checkDate.getUTCMonth() !== month - 1 ||
    checkDate.getUTCDate() !== day
  ) {
    return null;
  }

  const guessParts = getIstWallParts(checkDate);
  if (!guessParts) {
    return null;
  }

  const guessWallMs = Date.UTC(
    guessParts.year,
    guessParts.month - 1,
    guessParts.day,
    guessParts.hour,
    guessParts.minute,
    guessParts.second
  );
  const candidateMs = targetWallMs - (guessWallMs - targetWallMs);

  const verifiedParts = getIstWallParts(new Date(candidateMs));
  if (!verifiedParts) {
    return null;
  }

  const verifiedWallMs = Date.UTC(
    verifiedParts.year,
    verifiedParts.month - 1,
    verifiedParts.day,
    verifiedParts.hour,
    verifiedParts.minute,
    verifiedParts.second
  );
  const finalMs = candidateMs - (verifiedWallMs - targetWallMs);
  const finalParts = getIstWallParts(new Date(finalMs));
  if (
    !finalParts ||
    finalParts.year !== year ||
    finalParts.month !== month ||
    finalParts.day !== day ||
    finalParts.hour !== hour ||
    finalParts.minute !== minute ||
    finalParts.second !== second
  ) {
    return null;
  }

  return new Date(finalMs).toISOString().replace(/\.000Z$/, "Z");
}
