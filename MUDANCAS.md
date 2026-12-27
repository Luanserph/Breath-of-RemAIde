# Diário de mudanças

O que o Breath of Embers foi acrescentando ao [bof4-recomp](https://github.com/plaught-armor/bof4-recomp), da versão mais nova para a mais antiga. O detalhe técnico fica em `docs/port-changes.md`, dentro do código depois de aplicado o `patches/jogo.patch`.

## 0.21

Três estilos de janela para escolher: Clássico, Noturno e Limpo. Fica em F10 > Visual. O desenho é o mesmo, só o papel muda de cor, e as letras acompanham. O número de HP também ficou mais claro, porque sumia em cima da areia.

A Nina voltou a ter olhos. Eles usam o mesmo preto da sombra do chão, e o programa tirava os dois. Valia para qualquer lutador com olhos dessa cor.

Na 0.20 eu limitei demais o tempo para redesenhar os personagens, e alguém podia piscar para o desenho antigo no meio de um golpe. Consertado.

O chão das cenas de dragão, que pulsa em roxo, nunca aparecia em HD: as cores mudam a cada quadro e a textura nova não reconhecia a antiga. Agora a cor vem do jogo e o traço vem da textura nova. Serve para tudo que brilha e pulsa.

Neste repositório, o código passou a existir em arquivos de verdade, na pasta `codigo`, e os GIFs de caminhada e batalha foram regravados na velocidade certa.

## 0.20

Entrar em batalha parava a tela por quase meio segundo, e a culpa era nossa: a cada luta o programa redesenhava todos os personagens de uma vez, e só a conta do volume (a luz que arredonda o desenho) comia 375 ms. A conta foi refeita e agora cada quadro redesenha só um pouco.

Os menus tinham uma imagem inventada entre um passo do cursor e o seguinte. Num mapa isso é movimento; num menu parece defeito. Saiu.

A caixa do combo era a última peça da batalha no pixel antigo. Moldura, número, "Hits!" e "Dano" foram redesenhados no mesmo lugar e do mesmo tamanho.

## 0.19

A versão da fluidez, feita em cima do primeiro registro de uma partida de verdade, numa RTX 5070 com monitor de 120 Hz.

O registro contou uma história que olho nenhum contaria. Na média o jogo tinha folga, só que o trabalho vinha em solavanco: um quadro levava 20 ms, o seguinte 3, o outro 20 de novo. Metade chegava atrasada. O programa mandava o desenho para a placa e ficava parado esperando, três vezes por quadro. Agora ele manda e segue trabalhando enquanto a placa desenha.

A outra metade era o monitor. A SDL que vem com o Odin é antiga e não sabe acompanhar o ritmo da tela, então nem num monitor de 120 Hz o jogo sincronizava. A versão nova sabe.

O mesmo registro entregou um defeito do F10: um grupo de três sem o Ryu enchia a tela de lixo. O disco guarda os personagens dos mapas em trios, e o Ryu está em todos eles. De três em diante ele agora vai junto, na frente ou atrás.

A parte da fluidez não mudou um pixel: comparei as imagens das cenas de antes e de depois e são idênticas.

## 0.18

O Meteoro travava a tela: a Nina parada no preto, sem som, até a cena acabar por trás. Não era o jogo que parava. Existe uma opção que pula as cenas já vistas, e ela reconhecia cada cena pelo primeiro arquivo que o disco lia. Só que várias delas começam pelo mesmo arquivo. Quem tinha visto a GigaFlama "já tinha visto" o Meteoro, e o jogo segurava a imagem enquanto corria com a cena escondida.

Agora cada cena é reconhecida pela magia, a opção vem desligada, e quando está ligada avisa na tela que está pulando.

## 0.17

Dá para montar o grupo que quiser: F10, página Grupo. Ryu, Nina, Cray, Scias, Ursula e Ershin andam, abrem o menu e lutam juntos desde a primeira hora de jogo. O Fou-Lu só entra sozinho, porque o disco guarda a arte de batalha dele separada da dos outros.

As sombras caíam para trás das pessoas em muitos mapas e pareciam pedaços soltos na altura do joelho. Agora caem para o lado, na direção das sombras que já vinham pintadas no chão, embaixo das cercas e das casas.

O jogo passou a escrever um diário de cada partida (`registro.txt`): quanto tempo cada trecho levou, e o que estava fazendo se travar. É a base para caçar as travadas e deixar tudo mais fluido.

O caderno de objetivos, que era só em inglês, agora fala português.

## 0.16

A versão dos dragões.

As cenas de transformação nunca tinham passado para HD, porque as texturas delas moram em arquivos separados dos mapas. Agora têm quatro vezes mais detalhe, e a noite dessas cenas voltou a ser preta: antes a poeira da arena continuava voando no meio do nada. O rastro das asas também deixou de acabar numa linha reta em tela larga. São dezesseis cenas ao todo. As que têm fundo pintado no tamanho da tela antiga aparecem em 4:3, inteiras, como foram feitas.

Para ver qualquer uma sem ter que chegar lá no jogo: F10, na página Batalha, "O próximo Atacar vira". Escolha o dragão, comece uma luta e mande atacar.

A luz nos personagens passou a vir do mesmo lado do sol de cada mapa. E sumiram os losangos azulados que apareciam debaixo das árvores em algumas matas; o programa achava que ali era o fundo de um lago.

O círculo preto que fecha a tela ao trocar de mapa agora cobre a tela larga inteira, sem fatia faltando.

## 0.15

A versão dos detalhes pequenos.

Item, magia, espada, escudo: todos os ícones foram redesenhados, um por um. Na batalha, a barra de vida do inimigo, a ordem dos turnos e a contagem de combo ainda estavam no pixel antigo ao lado de letras novas, e isso incomodava. Mais 112 rostos de quem conversa com você também entraram, fiéis ao desenho de antes.

O verde dos mapas foi repintado: 822 páginas de textura com folha e lâmina de grama.

A tela de título ganhou a aquarela do dragão de folhas.

Dois consertos de tela larga: o céu do moinho agora vai até a borda, e o amarelo que vazava atrás de alguns cenários acabou.

## 0.14

Os personagens ganharam volume. É luz e sombra em degraus de pixel, por cima do desenho, e dá para regular a força.

O cânion da descida depois do deserto deixou de ter buracos brancos no chão. O anel de conjuração, que quase foi removido por engano, virou colunas de luz.

O painel de debug e os avisos passaram a falar português ou inglês. E a areia no ar ficou mais leve, porque estava escondendo o cenário.

## 0.13

A pedido de um amigo, entrou o pixel perfeito, e com ele as linhas de TV de tubo. O padrão virou o pixel definido: metade do tamanho, ainda pixelado.

Todo lugar tinha a mesma poeirinha de cores diferentes. Agora são dezesseis tipos de ambiente, cada um com seu movimento. Vieram junto a chuva, a neve, a água com reflexo, os números de batalha novos e o tranco quando o golpe acerta.

## 0.12

O mapa-múndi e a pescaria: moldura, legenda, placas, nomes e o menu de pesca em alta resolução.

## 0.11

As texturas de todos os mapas e arenas, ampliadas quatro vezes. Foi a que mais mudou o jogo de uma vez só. O serrilhado do 3D e das sombras também foi embora.

## 0.10

Todos os sprites em alta resolução: grupo, moradores, inimigos e chefes. Título e filme de abertura também.

E um passo para trás. Os retratos refeitos na versão anterior não estavam fiéis, então o desenho original voltou.

## 0.9

A tela de Status passou a mostrar o personagem de corpo inteiro. As letras pararam de deformar nos menus, e o áudio parou de engasgar.

## Antes disso

Foi quando o jogo virou HD-2D: luz, partículas, foco de câmera, hora do dia, sombra com a forma de cada um, tela larga. Os menus e as letras foram refeitos pela primeira vez. Chegaram o modo foto, o avanço rápido e o painel de debug.
