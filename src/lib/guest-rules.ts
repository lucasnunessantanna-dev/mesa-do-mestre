import { z } from "zod";

export const guestTokenSchema = z.string().regex(/^[0-9a-f]{64}$/);
export const guestIdentitySchema = z.object({ id: z.uuid() });
export const guestCharacterSchema = z.object({
  id: z.uuid(),
  name: z.string(),
  class_id: z.string(),
  hp: z.number(),
  mana: z.number(),
  coins: z.number(),
  clan: z.string(),
});
export const guestCampaignSchema = z.object({
  id: z.uuid(),
  name: z.string(),
  code: z.string(),
  master_id: z.uuid(),
  created_at: z.string(),
});
export const guestRoomSchema = guestCampaignSchema.omit({ created_at: true }).extend({
  isMaster: z.boolean(),
  players: z.array(
    z.object({
      id: z.uuid(),
      user_id: z.uuid(),
      character_name: z.string(),
      class_id: z.string(),
      hp: z.number(),
      mana: z.number(),
      clan: z.string(),
    }),
  ),
});
