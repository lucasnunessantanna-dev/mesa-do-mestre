import { describe, expect, it } from "vitest";
import { clans } from "@/lib/clans";
import { characterInput } from "@/lib/room-rules";

describe("Initial clan choice", () => {
  it("offers three selectable initial clans", () => {
    expect(clans).toHaveLength(3);
    for (const clan of clans) {
      expect(
        characterInput.safeParse({ name: "Arion", classId: "mago", clan: clan.id }).success,
      ).toBe(true);
    }
  });
  it("requires a valid chosen clan when saving a new character", () => {
    expect(characterInput.safeParse({ name: "Arion", classId: "mago" }).success).toBe(false);
    expect(
      characterInput.safeParse({ name: "Arion", classId: "mago", clan: "invalid" }).success,
    ).toBe(false);
  });
});
