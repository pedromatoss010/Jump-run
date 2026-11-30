extends CharacterBody2D

@export var vel_patrulha: float = 40.0
@export var vel_ataque: float = 130.0
@export var vida: int = 6
@export var cooldown_ataque: float = 0.5
@export var distancia_ataque: float = 30.0
@export var alcance_vertical_ataque: float = 80.0
@export var limite_altura_visao: float = 90.0
@export var tempo_impacto: float = 0.2        # Momento do golpe dentro da animação "attack"
@export var tempo_atordoado: float = 0.25     # Tempo travado após levar dano
@export var tempo_invulneravel: float = 0.15  # Evita levar 2 danos do mesmo golpe

var direcao: int = -1
var gravidade: float = ProjectSettings.get_setting("physics/2d/default_gravity")

enum Estado { PATRULHANDO, ATACANDO, MORTO }
var estado: Estado = Estado.PATRULHANDO

var player: Node2D = null
var player_na_visao: bool = false
var is_attacking: bool = false
var is_hit: bool = false

var tempo_ataque: float = 0.0
var duracao_ataque: float = 0.5
var dano_aplicado: bool = false
var cooldown_restante: float = 0.0
var tempo_hit: float = 0.0
var invulneravel_restante: float = 0.0

@onready var visual: Node2D = $Visual
@onready var sensor_chao: RayCast2D = $Visual/SensorChao
@onready var anim: AnimationPlayer = $AnimationPlayer
@onready var sprite: Sprite2D = $Visual/Sprite2D
@onready var hitbox: Area2D = $Visual/HitBox_Inimigo
@onready var colisao: CollisionShape2D = $CollisionShape2D
@onready var area_visao: Area2D = $Visual/AreaDeVisao

func _ready() -> void:
	add_to_group("inimigos")
	atualizar_orientacao(direcao)
	hitbox.collision_mask = 3
	area_visao.collision_mask = 3
	if anim.has_animation("attack"):
		duracao_ataque = anim.get_animation("attack").length

func _physics_process(delta: float) -> void:
	if estado == Estado.MORTO:
		return

	if not is_on_floor():
		velocity.y += gravidade * delta

	cooldown_restante = maxf(cooldown_restante - delta, 0.0)
	invulneravel_restante = maxf(invulneravel_restante - delta, 0.0)

	# Player sumiu ou morreu: volta a patrulhar
	if player != null and not _player_valido():
		resetar_para_patrulha()

	# Atordoado após levar dano (mantém gravidade e knockback)
	if is_hit:
		tempo_hit -= delta
		velocity.x = move_toward(velocity.x, 0.0, 400.0 * delta)
		if tempo_hit <= 0.0 and is_on_floor():
			is_hit = false
		move_and_slide()
		return

	# Golpe em andamento
	if is_attacking:
		processar_ataque(delta)
		move_and_slide()
		return

	match estado:
		Estado.PATRULHANDO:
			patrulhar()
		Estado.ATACANDO:
			atacar()

	move_and_slide()

func atualizar_orientacao(nova_direcao: int) -> void:
	if nova_direcao == 0:
		return
	direcao = nova_direcao
	visual.scale.x = abs(visual.scale.x) * -direcao

func patrulhar() -> void:
	if is_on_wall() or (is_on_floor() and not sensor_chao.is_colliding()):
		atualizar_orientacao(direcao * -1)

	velocity.x = direcao * vel_patrulha
	tocar("run")

	# Player já estava na área de visão, mas em outra altura, e agora chegou no mesmo andar
	if player_na_visao and _pode_focar():
		estado = Estado.ATACANDO

func atacar() -> void:
	# Perdeu o player (outra plataforma, atrás de parede ou morto)
	if not _pode_focar():
		resetar_para_patrulha()
		return

	var dist_x = player.global_position.x - global_position.x
	var dist_y = abs(player.global_position.y - global_position.y)

	# Zona morta: não fica virando sem parar quando o player está em cima dele
	if abs(dist_x) > 6.0:
		atualizar_orientacao(int(sign(dist_x)))

	if abs(dist_x) <= distancia_ataque and dist_y <= alcance_vertical_ataque:
		velocity.x = 0
		if cooldown_restante <= 0.0:
			iniciar_ataque()
		else:
			tocar("idle")
	elif is_on_floor() and not sensor_chao.is_colliding():
		# Não se joga da plataforma correndo atrás do player
		velocity.x = 0
		tocar("idle")
	else:
		velocity.x = direcao * vel_ataque
		tocar("run")

func iniciar_ataque() -> void:
	is_attacking = true
	dano_aplicado = false
	tempo_ataque = 0.0
	velocity.x = 0
	anim.stop()
	anim.play("attack")

func processar_ataque(delta: float) -> void:
	velocity.x = 0
	tempo_ataque += delta

	# Frame de impacto: aplica o dano UMA vez por golpe
	if not dano_aplicado and tempo_ataque >= tempo_impacto:
		dano_aplicado = true
		if _player_valido():
			var dist_x = player.global_position.x - global_position.x
			var dist_y = abs(player.global_position.y - global_position.y)
			var de_frente = int(sign(dist_x)) == direcao or abs(dist_x) < 6.0
			if abs(dist_x) <= distancia_ataque + 4 and dist_y <= alcance_vertical_ataque and de_frente:
				if player.has_method("tomar_dano"):
					player.tomar_dano(2)

	# Fim da animação: entra em cooldown
	if tempo_ataque >= duracao_ataque:
		is_attacking = false
		cooldown_restante = cooldown_ataque

func resetar_para_patrulha() -> void:
	estado = Estado.PATRULHANDO
	if not player_na_visao or not _player_valido():
		player = null

func _player_valido() -> bool:
	return player != null and is_instance_valid(player) and player.get("is_dead") != true

func _pode_focar() -> bool:
	if not _player_valido():
		return false
	if abs(player.global_position.y - global_position.y) > limite_altura_visao:
		return false
	return _tem_linha_de_visao()

func _tem_linha_de_visao() -> bool:
	# Raio do porco até o player: se bater em parede/chão (layer 1), ele não enxerga
	var origem = global_position + Vector2(0, -6)
	var destino = player.global_position + Vector2(0, -6)
	var excluir: Array[RID] = [get_rid()]
	if player is CollisionObject2D:
		excluir.append(player.get_rid())
	var query = PhysicsRayQueryParameters2D.create(origem, destino, 1, excluir)
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

func _eh_o_player(body: Node) -> bool:
	if body == self:
		return false
	return body.is_in_group("player") or body.name == "Player"

func tocar(nome: String) -> void:
	if anim.current_animation != nome:
		anim.play(nome)

func _on_hit_box_inimigo_body_entered(body: Node2D) -> void:
	if not _eh_o_player(body) or estado == Estado.MORTO:
		return
	if is_attacking or is_hit or cooldown_restante > 0.0:
		return
	if abs(body.global_position.y - global_position.y) > alcance_vertical_ataque:
		return
	player = body
	estado = Estado.ATACANDO
	atualizar_orientacao(int(sign(body.global_position.x - global_position.x)))
	iniciar_ataque()

func tomar_dano(dano_recebido: int) -> void:
	if estado == Estado.MORTO or invulneravel_restante > 0.0:
		return

	invulneravel_restante = tempo_invulneravel
	vida -= dano_recebido
	is_attacking = false  # Golpe do porco é interrompido

	# Descobre de que lado veio o golpe e já entra em combate com o atacante
	var lado = -direcao
	var atacante = get_tree().get_first_node_in_group("player")
	if atacante:
		var s = int(sign(global_position.x - atacante.global_position.x))
		if s != 0:
			lado = s
		player = atacante
		estado = Estado.ATACANDO
	atualizar_orientacao(-lado)

	if vida <= 0:
		morrer()
		return

	# Reação a dano: knockback para longe do atacante + piscar vermelho
	is_hit = true
	tempo_hit = tempo_atordoado
	velocity = Vector2(lado * 80, -60)
	tocar("idle")

	var tween = create_tween()
	tween.tween_property(sprite, "modulate", Color(1, 0.2, 0.2), 0.1)
	tween.tween_property(sprite, "modulate", Color.WHITE, 0.1)

func morrer() -> void:
	estado = Estado.MORTO
	is_attacking = false
	tocar("dead")
	await anim.animation_finished
	velocity = Vector2.ZERO
	colisao.set_deferred("disabled", true)
	hitbox.set_deferred("monitoring", false)
	area_visao.set_deferred("monitoring", false)

	var tween = create_tween()
	tween.tween_property(visual, "modulate", Color(1, 0, 0, 0), 0.35)
	await tween.finished
	queue_free()

func _on_area_de_visao_body_entered(body: Node2D) -> void:
	if _eh_o_player(body) and estado != Estado.MORTO:
		player = body
		player_na_visao = true
		if _pode_focar():
			estado = Estado.ATACANDO

func _on_area_de_visao_body_exited(body: Node2D) -> void:
	if body == player and estado != Estado.MORTO:
		player_na_visao = false
		resetar_para_patrulha()
