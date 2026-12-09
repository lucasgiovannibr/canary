-- MOTD da guilda editado pelo site (guilds.motd). O Canary não lê essa coluna ao carregar a guilda;
-- este script copia o texto para a guilda em memória a cada login, e o canal da guilda mostra
-- "Message of the Day" quando o jogador abre o canal. Mudança feita no site vale a partir do próximo login.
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
