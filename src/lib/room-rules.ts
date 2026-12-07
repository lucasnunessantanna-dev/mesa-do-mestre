import { z } from "zod";
export const MAX_PLAYERS = 6;
export const roomCodeSchema = z.string().regex(/^\d{4}$/, "Informe um código de 4 dígitos.");
// A shared invite link carries the code as ?codigo=; keep only a usable 4-digit code.
// The router JSON-parses query values, so ?codigo=4882 arrives as the number 4882.
export const inviteCode = (value: unknown): string => {
  const raw =
    typeof value === "string"
      ? value
      : typeof value === "number" && Number.isFinite(value)
        ? String(value)
        : "";
  return raw.replace(/\D/g, "").slice(0, 4);
};
export const characterInput = z.object({
  name: z.string().trim().min(1, "Escolha um nome.").max(80),
  classId: z.enum(["guerreiro", "mago", "espadachim"]),
  clan: z.enum(["lobo_cinzento", "lua_prateada", "chama_rubra"]),
});
export const campaignInput = z.object({
  name: z.string().trim().min(1, "Informe o nome da campanha.").max(80),
});
export const joinInput = z.object({ code: roomCodeSchema, characterId: z.uuid() });
