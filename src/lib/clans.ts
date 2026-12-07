export const clans = [
  { id: "lobo_cinzento", name: "Lobo Cinzento" },
  { id: "lua_prateada", name: "Lua Prateada" },
  { id: "chama_rubra", name: "Chama Rubra" },
] as const;
export const clanName = (id: string | null) =>
  clans.find((clan) => clan.id === id)?.name ?? "Sem clã";
