import { describe, expect, it } from "vitest";
import {
  formatPaiseToInr,
  istInputToUtcIso,
  parseDecimalToPaise,
  toIstDateTimeLocalInput
} from "./format";

describe("IST/UTC conversion and paise formatting", () => {
  it("converts IST datetime-local strings to UTC ISO 8601 including midnight crossing into the previous UTC day", () => {
    expect(istInputToUtcIso("2027-06-01T18:30")).toBe("2027-06-01T13:00:00Z");
    expect(istInputToUtcIso("2027-05-15T01:00")).toBe("2027-05-14T19:30:00Z");
    expect(toIstDateTimeLocalInput("2027-05-14T19:30:00Z")).toBe("2027-05-15T01:00");
  });

  it("rejects invalid calendar dates and malformed IST datetime strings", () => {
    expect(istInputToUtcIso("2027-02-29T10:00")).toBeNull();
    expect(istInputToUtcIso("2027-04-31T10:00")).toBeNull();
    expect(istInputToUtcIso("2027-13-01T10:00")).toBeNull();
    expect(istInputToUtcIso("not-a-date")).toBeNull();
    expect(istInputToUtcIso("")).toBeNull();
  });

  it("parses decimal INR strings into exact paise and formats paise back to Indian Rupee notation", () => {
    expect(parseDecimalToPaise("1500.5")).toBe(150050n);
    expect(parseDecimalToPaise("-10")).toBeNull();
    expect(parseDecimalToPaise("10.999")).toBeNull();
    expect(formatPaiseToInr(150050n * 3n)).toBe("₹4,501.50");
    expect(formatPaiseToInr(15000050n)).toBe("₹1,50,000.50");
  });
});
