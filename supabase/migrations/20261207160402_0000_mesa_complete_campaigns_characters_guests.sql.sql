/*
# Mesa do Mestre — estrutura completa (personagens, campanhas, convidados)

1. Novas tabelas
- `characters`: personagens criados pelos jogadores (nome, classe, clã, hp, mana, moedas).
- `campaigns`: campanhas criadas pelos mestres, cada uma com código de 4 dígitos.
- `campaign_players`: jogadores que entraram em uma campanha (máximo de 6 por sala).
- `room_join_attempts`: limita tentativas de entrar em uma sala a 10 por minuto.
- `guest_sessions`: sessões de acesso como convidado (token protegido por hash).

2. Tabelas modificadas
- `characters` e `campaign_players` ganham a coluna `clan` (lobo_cinzento, lua_prateada, chama_rubra).

3. Funções
- `my_campaign_ids`: campanhas em que o usuário é mestre ou jogador.
- `create_character` / `create_character_with_clan`: cria personagem com atributos por classe.
- `create_campaign`: cria campanha com código único de 4 dígitos.
- `join_campaign`: entra em uma campanha por código, com checagens de limite e taxa.
- `leave_campaign`: sai de uma campanha.
- `guest_action`: ações do modo convidado (identidade, personagens, salvar, criar, entrar, sair, sala).

4. Segurança
- RLS ativado em todas as tabelas.
- Personagens visíveis/editáveis apenas pelo dono.
- Campanhas visíveis apenas a mestre e jogadores daquela campanha.
- Funções com EXECUTE restrito às funções/serviços autorizados.

5. Notas
- Gatilho copia o clã do personagem para o jogador que entra na campanha.
- Sem transações explícitas (o ambiente já envolve a migração em transação).
*/

CREATE TABLE IF NOT EXISTS public.characters (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL, name text NOT NULL CHECK(length(trim(name)) BETWEEN 1 AND 80), class_id text NOT NULL CHECK(class_id IN ('guerreiro','mago','espadachim')), hp integer NOT NULL, mana integer NOT NULL, coins integer NOT NULL DEFAULT 0, created_at timestamptz NOT NULL DEFAULT now());
GRANT SELECT ON public.characters TO authenticated; GRANT ALL ON public.characters TO service_role;
ALTER TABLE public.characters ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS characters_owner_read ON public.characters;
CREATE POLICY characters_owner_read ON public.characters FOR SELECT TO authenticated USING(user_id=(select auth.uid()));
CREATE INDEX IF NOT EXISTS characters_user_created ON public.characters(user_id,created_at DESC);

CREATE TABLE IF NOT EXISTS public.campaigns (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), master_id uuid NOT NULL, name text NOT NULL CHECK(length(trim(name)) BETWEEN 1 AND 80), code text NOT NULL UNIQUE CHECK(code ~ '^[0-9]{4}$'), created_at timestamptz NOT NULL DEFAULT now());
GRANT SELECT ON public.campaigns TO authenticated; GRANT ALL ON public.campaigns TO service_role;
ALTER TABLE public.campaigns ENABLE ROW LEVEL SECURITY;
CREATE INDEX IF NOT EXISTS campaigns_master_created ON public.campaigns(master_id,created_at DESC);

CREATE TABLE IF NOT EXISTS public.campaign_players (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL REFERENCES public.campaigns(id) ON DELETE CASCADE, user_id uuid NOT NULL, character_id uuid NOT NULL REFERENCES public.characters(id), character_name text NOT NULL, class_id text NOT NULL, hp integer NOT NULL, mana integer NOT NULL, joined_at timestamptz NOT NULL DEFAULT now(), UNIQUE(campaign_id,user_id));
GRANT SELECT ON public.campaign_players TO authenticated; GRANT ALL ON public.campaign_players TO service_role;
ALTER TABLE public.campaign_players ENABLE ROW LEVEL SECURITY;
CREATE INDEX IF NOT EXISTS campaign_players_user_campaign ON public.campaign_players(user_id,campaign_id);
CREATE INDEX IF NOT EXISTS campaign_players_character ON public.campaign_players(character_id);

CREATE OR REPLACE FUNCTION public.my_campaign_ids() RETURNS SETOF uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$ SELECT id FROM public.campaigns WHERE master_id=auth.uid() UNION SELECT campaign_id FROM public.campaign_players WHERE user_id=auth.uid() $$;
REVOKE EXECUTE ON FUNCTION public.my_campaign_ids() FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.my_campaign_ids() TO authenticated,service_role;

DROP POLICY IF EXISTS campaigns_member_read ON public.campaigns;
CREATE POLICY campaigns_member_read ON public.campaigns FOR SELECT TO authenticated USING(id IN (select public.my_campaign_ids()));
DROP POLICY IF EXISTS campaign_players_member_read ON public.campaign_players;
CREATE POLICY campaign_players_member_read ON public.campaign_players FOR SELECT TO authenticated USING(campaign_id IN (select public.my_campaign_ids()));

CREATE TABLE IF NOT EXISTS public.room_join_attempts (user_id uuid PRIMARY KEY, attempted_at timestamptz NOT NULL DEFAULT now(), attempts integer NOT NULL DEFAULT 0);
GRANT ALL ON public.room_join_attempts TO service_role;
ALTER TABLE public.room_join_attempts ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.create_character(p_name text,p_class text) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ DECLARE v_id uuid; v_hp integer; v_mana integer; BEGIN IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre na sua conta.'; END IF; IF p_class='guerreiro' THEN v_hp:=120; v_mana:=35; ELSIF p_class='mago' THEN v_hp:=70; v_mana:=130; ELSIF p_class='espadachim' THEN v_hp:=95; v_mana:=65; ELSE RAISE EXCEPTION 'Classe inválida.'; END IF; INSERT INTO public.characters(user_id,name,class_id,hp,mana) VALUES(auth.uid(),trim(p_name),p_class,v_hp,v_mana) RETURNING id INTO v_id; RETURN v_id; END $$;
REVOKE EXECUTE ON FUNCTION public.create_character(text,text) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.create_character(text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_campaign(p_name text) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ DECLARE v_id uuid; v_code text; BEGIN IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre na sua conta.'; END IF; FOR i IN 1..100 LOOP v_code:=lpad(floor(random()*10000)::integer::text,4,'0'); BEGIN INSERT INTO public.campaigns(master_id,name,code) VALUES(auth.uid(),trim(p_name),v_code) RETURNING id INTO v_id; RETURN v_id; EXCEPTION WHEN unique_violation THEN CONTINUE; END; END LOOP; RAISE EXCEPTION 'Não foi possível gerar um código. Tente novamente.'; END $$;
REVOKE EXECUTE ON FUNCTION public.create_campaign(text) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.create_campaign(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.join_campaign(p_code text,p_character uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ DECLARE v_campaign public.campaigns; v_character public.characters; v_attempt public.room_join_attempts; BEGIN IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre na sua conta.'; END IF;
INSERT INTO public.room_join_attempts(user_id) VALUES(auth.uid()) ON CONFLICT DO NOTHING;
SELECT * INTO v_attempt FROM public.room_join_attempts WHERE user_id=auth.uid() FOR UPDATE;
IF v_attempt.attempted_at < now()-interval '1 minute' THEN UPDATE public.room_join_attempts SET attempts=0,attempted_at=now() WHERE user_id=auth.uid(); v_attempt.attempts:=0; END IF;
IF v_attempt.attempts>=10 THEN RETURN jsonb_build_object('error','Muitas tentativas. Aguarde um minuto.'); END IF;
UPDATE public.room_join_attempts SET attempts=attempts+1 WHERE user_id=auth.uid();
IF p_code !~ '^[0-9]{4}$' THEN RETURN jsonb_build_object('error','Informe um código de 4 dígitos.'); END IF;
SELECT * INTO v_character FROM public.characters WHERE id=p_character AND user_id=auth.uid(); IF NOT FOUND THEN RETURN jsonb_build_object('error','Escolha um personagem da sua conta.'); END IF;
SELECT * INTO v_campaign FROM public.campaigns WHERE code=p_code FOR UPDATE; IF NOT FOUND THEN RETURN jsonb_build_object('error','Campanha não encontrada. Confira o código.'); END IF;
IF v_campaign.master_id=auth.uid() THEN RETURN jsonb_build_object('error','Você já é o mestre desta campanha. Use outra conta para jogar.'); END IF;
IF EXISTS(SELECT 1 FROM public.campaign_players WHERE campaign_id=v_campaign.id AND user_id=auth.uid()) THEN RETURN jsonb_build_object('campaign_id',v_campaign.id); END IF;
IF (SELECT count(*) FROM public.campaign_players WHERE campaign_id=v_campaign.id)>=6 THEN RETURN jsonb_build_object('error','A sala está cheia: máximo de 6 jogadores.'); END IF;
INSERT INTO public.campaign_players(campaign_id,user_id,character_id,character_name,class_id,hp,mana) VALUES(v_campaign.id,auth.uid(),v_character.id,v_character.name,v_character.class_id,v_character.hp,v_character.mana);
RETURN jsonb_build_object('campaign_id',v_campaign.id); END $$;
REVOKE EXECUTE ON FUNCTION public.join_campaign(text,uuid) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.join_campaign(text,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.leave_campaign(p_campaign uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ BEGIN IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre na sua conta.'; END IF; PERFORM 1 FROM public.campaigns WHERE id=p_campaign FOR UPDATE; DELETE FROM public.campaign_players WHERE campaign_id=p_campaign AND user_id=auth.uid(); END $$;
REVOKE EXECUTE ON FUNCTION public.leave_campaign(uuid) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.leave_campaign(uuid) TO authenticated;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid='public.characters'::regclass AND attname='clan' AND NOT attisdropped) THEN
    ALTER TABLE public.characters ADD COLUMN clan text CHECK(clan IN ('lobo_cinzento','lua_prateada','chama_rubra'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid='public.campaign_players'::regclass AND attname='clan' AND NOT attisdropped) THEN
    ALTER TABLE public.campaign_players ADD COLUMN clan text CHECK(clan IN ('lobo_cinzento','lua_prateada','chama_rubra'));
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.create_character_with_clan(p_name text,p_class text,p_clan text) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ DECLARE v_id uuid; BEGIN IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Entre na sua conta.'; END IF; IF p_clan NOT IN ('lobo_cinzento','lua_prateada','chama_rubra') OR p_clan IS NULL THEN RAISE EXCEPTION 'Escolha um clã.'; END IF; v_id:=public.create_character(p_name,p_class); UPDATE public.characters SET clan=p_clan WHERE id=v_id AND user_id=auth.uid(); RETURN v_id; END $$;
REVOKE EXECUTE ON FUNCTION public.create_character_with_clan(text,text,text) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.create_character_with_clan(text,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.assign_player_clan() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ BEGIN SELECT clan INTO NEW.clan FROM public.characters WHERE id=NEW.character_id; RETURN NEW; END $$;
REVOKE EXECUTE ON FUNCTION public.assign_player_clan() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS campaign_player_clan ON public.campaign_players;
CREATE TRIGGER campaign_player_clan BEFORE INSERT ON public.campaign_players FOR EACH ROW EXECUTE FUNCTION public.assign_player_clan();

CREATE TABLE IF NOT EXISTS public.guest_sessions (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), token_hash text NOT NULL UNIQUE CHECK (token_hash ~ '^[0-9a-f]{64}$'), rate_key text NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), expires_at timestamptz NOT NULL DEFAULT now()+interval '30 days');
GRANT ALL ON public.guest_sessions TO service_role;
ALTER TABLE public.guest_sessions ENABLE ROW LEVEL SECURITY;
CREATE INDEX IF NOT EXISTS guest_sessions_rate_created_idx ON public.guest_sessions(rate_key,created_at);

CREATE OR REPLACE FUNCTION public.create_guest_session(p_hash text,p_rate_key text) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ DECLARE v_id uuid; BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(p_rate_key,0)); IF (SELECT count(*) FROM public.guest_sessions WHERE rate_key=p_rate_key AND created_at>now()-interval '1 hour')>=20 THEN RAISE EXCEPTION 'Muitas sessões. Tente mais tarde.'; END IF; INSERT INTO public.guest_sessions(token_hash,rate_key) VALUES(p_hash,p_rate_key) RETURNING id INTO v_id; RETURN v_id; END $$;
REVOKE ALL ON FUNCTION public.create_guest_session(text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.create_guest_session(text,text) TO service_role;

CREATE OR REPLACE FUNCTION public.guest_action(p_hash text,p_action text,p_data jsonb DEFAULT '{}'::jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ DECLARE v_uid uuid; v_room public.campaigns; v_result jsonb; BEGIN
SELECT id INTO v_uid FROM public.guest_sessions WHERE token_hash=p_hash AND expires_at>now(); IF v_uid IS NULL THEN RAISE EXCEPTION 'Sessão de convidado encerrada. Entre novamente como convidado.'; END IF;
PERFORM set_config('request.jwt.claim.sub',v_uid::text,true); PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_uid,'role','authenticated')::text,true);
CASE p_action
WHEN 'identity' THEN RETURN jsonb_build_object('id',v_uid);
WHEN 'end' THEN UPDATE public.guest_sessions SET expires_at=now() WHERE id=v_uid; RETURN 'true'::jsonb;
WHEN 'characters' THEN SELECT coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) INTO v_result FROM (SELECT id,name,class_id,hp,mana,coins,clan FROM public.characters WHERE user_id=v_uid ORDER BY created_at DESC LIMIT 100) t; RETURN v_result;
WHEN 'save' THEN RETURN to_jsonb(public.create_character_with_clan(p_data->>'name',p_data->>'classId',p_data->>'clan'));
WHEN 'create' THEN RETURN to_jsonb(public.create_campaign(p_data->>'name'));
WHEN 'join' THEN RETURN public.join_campaign(p_data->>'code',(p_data->>'characterId')::uuid);
WHEN 'leave' THEN PERFORM public.leave_campaign((p_data->>'id')::uuid); RETURN 'true'::jsonb;
WHEN 'campaigns' THEN SELECT coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) INTO v_result FROM (SELECT id,name,code,master_id,created_at FROM public.campaigns WHERE id IN (SELECT public.my_campaign_ids()) ORDER BY created_at DESC LIMIT 100) t; RETURN v_result;
WHEN 'room' THEN SELECT * INTO v_room FROM public.campaigns WHERE id=(p_data->>'id')::uuid AND id IN (SELECT public.my_campaign_ids()); IF NOT FOUND THEN RAISE EXCEPTION 'Campanha não encontrada ou sem acesso.'; END IF; SELECT coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) INTO v_result FROM (SELECT id,user_id,character_name,class_id,hp,mana,clan FROM public.campaign_players WHERE campaign_id=v_room.id ORDER BY joined_at LIMIT 6) t; RETURN jsonb_build_object('id',v_room.id,'name',v_room.name,'code',v_room.code,'master_id',v_room.master_id,'players',v_result,'isMaster',v_room.master_id=v_uid);
ELSE RAISE EXCEPTION 'Ação inválida.'; END CASE; END $$;
REVOKE ALL ON FUNCTION public.guest_action(text,text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.guest_action(text,text,jsonb) TO service_role;
