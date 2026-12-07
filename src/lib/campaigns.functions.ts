import { createServerFn } from "@tanstack/react-start";
import { z } from "zod";
import { requirePlaySession } from "@/lib/play-session.middleware";
import { guestCharacterSchema, guestCampaignSchema, guestRoomSchema } from "./guest-rules";
import { campaignInput, characterInput, joinInput } from "@/lib/room-rules";

export const listCharacters = createServerFn({ method: "GET" })
  .middleware([requirePlaySession])
  .handler(async ({ context }) => {
    if (!context.supabase) {
      const { guestAction } = await import("./guest.server");
      return z
        .array(guestCharacterSchema)
        .parse(await guestAction(context.guestToken, "characters"));
    }
    const { data, error } = await context.supabase
      .from("characters")
      .select("id,name,class_id,hp,mana,coins,clan")
      .eq("user_id", context.userId)
      .order("created_at", { ascending: false })
      .limit(100);
    if (error) throw new Error("Não foi possível carregar seus personagens.");
    return data;
  });
export const saveCharacter = createServerFn({ method: "POST" })
  .middleware([requirePlaySession])
  .inputValidator(characterInput)
  .handler(async ({ data, context }) => {
    if (!context.supabase) {
      const { guestAction } = await import("./guest.server");
      return z.uuid().parse(await guestAction(context.guestToken, "save", data));
    }
    const result = await context.supabase.rpc("create_character_with_clan", {
      p_name: data.name,
      p_class: data.classId,
      p_clan: data.clan,
    });
    if (result.error) throw new Error("Não foi possível salvar o personagem.");
    return result.data;
  });
export const listCampaigns = createServerFn({ method: "GET" })
  .middleware([requirePlaySession])
  .handler(async ({ context }) => {
    if (!context.supabase) {
      const { guestAction } = await import("./guest.server");
      return z.array(guestCampaignSchema).parse(await guestAction(context.guestToken, "campaigns"));
    }
    const { data, error } = await context.supabase
      .from("campaigns")
      .select("id,name,code,master_id,created_at")
      .order("created_at", { ascending: false })
      .limit(100);
    if (error) throw new Error("Não foi possível carregar as campanhas.");
    return data;
  });
export const createCampaign = createServerFn({ method: "POST" })
  .middleware([requirePlaySession])
  .inputValidator(campaignInput)
  .handler(async ({ data, context }) => {
    if (!context.supabase) {
      const { guestAction } = await import("./guest.server");
      return z.uuid().parse(await guestAction(context.guestToken, "create", data));
    }
    const result = await context.supabase.rpc("create_campaign", { p_name: data.name });
    if (result.error) throw new Error("Não foi possível criar a campanha. Tente novamente.");
    return result.data;
  });
export const joinCampaign = createServerFn({ method: "POST" })
  .middleware([requirePlaySession])
  .inputValidator(joinInput)
  .handler(async ({ data, context }) => {
    const result = context.supabase
      ? await context.supabase.rpc("join_campaign", {
          p_code: data.code,
          p_character: data.characterId,
        })
      : {
          data: await (
            await import("./guest.server")
          ).guestAction(context.guestToken, "join", data),
          error: null,
        };
    if (result.error) throw new Error("Não foi possível entrar na campanha.");
    const parsed = z
      .object({ error: z.string().optional(), campaign_id: z.uuid().optional() })
      .parse(result.data);
    if (parsed.error) throw new Error(parsed.error);
    if (!parsed.campaign_id) throw new Error("Não foi possível entrar na campanha.");
    return parsed.campaign_id;
  });
export const getCampaign = createServerFn({ method: "GET" })
  .middleware([requirePlaySession])
  .inputValidator(z.object({ id: z.uuid() }))
  .handler(async ({ data, context }) => {
    if (!context.supabase) {
      const { guestAction } = await import("./guest.server");
      return guestRoomSchema.parse(await guestAction(context.guestToken, "room", data));
    }
    const room = await context.supabase
      .from("campaigns")
      .select("id,name,code,master_id")
      .eq("id", data.id)
      .maybeSingle();
    if (room.error || !room.data) throw new Error("Campanha não encontrada ou sem acesso.");
    const players = await context.supabase
      .from("campaign_players")
      .select("id,user_id,character_name,class_id,hp,mana,clan")
      .eq("campaign_id", data.id)
      .order("joined_at")
      .limit(6);
    if (players.error) throw new Error("Não foi possível carregar os jogadores.");
    return {
      ...room.data,
      players: players.data,
      isMaster: room.data.master_id === context.userId,
    };
  });
export const leaveCampaign = createServerFn({ method: "POST" })
  .middleware([requirePlaySession])
  .inputValidator(z.object({ id: z.uuid() }))
  .handler(async ({ data, context }) => {
    if (!context.supabase) {
      const { guestAction } = await import("./guest.server");
      await guestAction(context.guestToken, "leave", data);
      return true;
    }
    const result = await context.supabase.rpc("leave_campaign", { p_campaign: data.id });
    if (result.error) throw new Error("Não foi possível sair da campanha.");
    return true;
  });
