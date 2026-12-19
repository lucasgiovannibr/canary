-- MOTD da guilda (guilds.motd). O Canary já lê essa coluna ao carregar a guilda (IOGuild::loadGuild) e a grava
-- quando o líder a edita no jogo (0x9C, saveGuildMotd). Este script só serve para pegar uma mudança feita pelo
-- site com a guilda já carregada: copia o texto para a guilda em memória a cada login. Mudança feita no site
-- vale a partir do próximo login de um membro.
local guildMotdLogin = CreatureEvent("GuildMotdLogin")

function guildMotdLogin.onLogin(player)
	local guild = player:getGuild()
	if not guild then
		return true
	end

	local resultId = db.storeQuery("SELECT `motd` FROM `guilds` WHERE `id` = " .. guild:getId())
	if resultId then
		guild:setMotd(Result.getString(resultId, "motd") or "")
		Result.free(resultId)
	end
	return true
end

guildMotdLogin:register()
