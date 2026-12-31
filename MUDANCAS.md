# Diário de mudanças

O que o Breath of Embers foi acrescentando ao [bof4-recomp](https://github.com/plaught-armor/bof4-recomp), da versão mais nova para a mais antiga. O detalhe técnico fica em [`fonte/docs/port-changes.md`](fonte/docs/port-changes.md).

## 0.43

- No remaster chovia no deserto da abertura, na hora em que a Nina vê a estrela cadente. O jogo desenha riscos de vento ali e eu lia como chuva. Um jogador contou que congelava nesse ponto. A chuva saiu de lá e, onde ela existe de verdade, pesa menos para a placa de vídeo.
- Na primeira cena do jogo, em tela larga, aparecia uma faixa preta à esquerda, porque o céu e a areia acabam no tamanho da TV antiga. A abertura agora fica em 4:3, com a luz da cena nos lados.
- Se a placa de vídeo passar uns segundos sem dar conta, o jogo desce a resolução da cena de 4 para 2 vezes e depois simplifica as luzes, e avisa. Quem subir a resolução de volta fica com o que escolheu.
- Se o jogo fechar sozinho, o `registro.txt` da pasta `bof4-recomp\port` agora diz onde foi. Mandar esse arquivo ajuda muito.
- Na floresta da montanha por onde o Fou-Lu passa, com a câmera em terceira pessoa, o chão sumia e ficava tudo preto. O jogo reserva espaço para um número fixo de pedaços de cenário por quadro, e as folhas gastavam tudo antes de chegar a vez do chão. Agora só entra na conta o que aparece na tela.
- O mesmo defeito escondia pedaços de outros mapas que mudam a luz ou fazem o chão ondular, como o da lava.
- Quando o Fou-Lu vira dragão, a tela larga fechava em 4:3 e ele subia entre duas margens pretas. Agora a parede de luz continua até as bordas e a cena toda fica em tela larga. Vale para as formas do Ryu também.
- Essa mesma cena engasgava em qualquer placa de vídeo. Cada pedaço da luz esperava o desenho inteiro acabar antes de começar, umas 190 vezes por quadro. Agora são 12.
- As cenas de dragão com fundo pintado para TV antiga e o filme de abertura continuam em 4:3, mas os lados pegam a luz da cena em vez de ficarem pretos.
- Nas arenas de penhasco sobrava um canto preto onde o cenário acaba. Ele ficou na sombra, na cor do lugar.

## 0.40

- Quem baixa agora joga com tudo o que aparece nas imagens. O launcher ganhou a etapa Artes em HD: ele tira os cenários, os retratos, o fundo do acampamento e o filme de abertura do seu disco e refaz tudo na sua placa de vídeo. É uma vez só, e dá para parar e continuar depois.
- A tela de título nova, com o Ryu e o Fou-Lu, também vale para todo mundo.
- Janelas, botões, ícones, barras e números redesenhados vêm no download.
- A legenda do filme sai no idioma do launcher.
- Apertar o botão parado num ponto de pulo, como o do Fou-Lu nas ruínas, travava o jogo para sempre: a imagem parava e só o som continuava. Agora ele pula.
- Inimigos grandes, como o Zaurus, apareciam com riscos no meio do corpo. Eles são montados em dezenas de pedaços, e com a visão mais aberta os pedaços não fechavam. Agora o bicho é encolhido inteiro de uma vez.
- Na caverna onde a Nina e o Ryu passam a noite, soprava vento com areia do deserto e o fundo ficava marrom. O calor da fogueira também desenhava um quadrado borrado atrás dela.
- As pedras verdes das ruínas espelhavam o Fou-Lu como se fossem água.
- No penhasco a caminho de Sarai, logo depois da tábua, a Nina e o Ryu ficavam presos entre as rochas. A passagem ali é só por uma quina, na diagonal, e a caminhada livre não sabia cortar quinas. Agora corta em todo lugar onde o jogo original deixa.
- No golpe perfeito o jogo inteiro desacelerava por um instante, e o som ia junto e ficava grave. Tirei a pausa. O anel de luz e a aproximação da câmera continuam.
- No mapa-múndi, a etiqueta em cima do Ryu aparecia sem o nome do lugar e os dois pontos do relógio ficavam em cima do número.
- O jogo fechava ao abrir a parte de visual do menu de debug.

## 0.37

- Visão mais aberta, no campo e na batalha. Cada uma tem o seu ajuste em Opções > Extras, de 1.0 (original) a 1.4.
- O anel do golpe perfeito não tem mais som próprio. Fica só a animação, com o som do jogo.
- Com as letras menores, o "Nível +1!" do fim da luta saía cortado no meio e os números ficavam espalhados. Os dois estão certos em qualquer tamanho.
- Instalação explicada passo a passo, com imagens, em português e em inglês.
- O projeto traz o `recomplauncher.json`, para quem usa o RecompLauncher.

## 0.36

- O golpe no tempo certo ganhou peso. No acerto perfeito, o tempo segura por um instante, a câmera chega perto e um anel de luz sai do impacto: dourado no ataque, azul na defesa. No bom, o anel é menor e o tempo não para.
- Em ataques de vários golpes, cada defesa seguida deixa o anel maior.
- Tudo isso faz parte da opção Impacto dos golpes e só aparece com o visual HD-2D ligado.

## 0.35

- A luz que desce sobre o Ryu na transformação em dragão era um retângulo amarelo chapado. Agora é um feixe, mais forte no meio e sumindo nas bordas.
- Em telas largas, o chão das arenas de batalha continua até a borda e os cantos escuros somem. Nas arenas de penhasco, como a da neve, ainda se vê onde o cenário acaba.

## 0.34

- Na página de Combos, "Agua" agora é "Água".
- Trailer novo e página do projeto arrumada: resumo e requisitos no começo, e imagens de tudo que entrou nas últimas versões.

## 0.33

- Ultrawide: quem tem monitor 21:9 pode usar a tela inteira, no campo e na batalha. É só ligar em Opções > Imagem > Ultrawide 21:9. Em algumas arenas de batalha o cenário acaba antes da borda, e os cantos ficam escuros.

## 0.32

- Com o menu novo aberto, o jogo acelerava umas cinco vezes e o controle parecia estar no turbo. A opção que passa rápido pelas telas pretas achava que o menu era uma tela preta. Agora ela sabe a diferença.
- Mestres e Diário não abriam no menu novo. Foram refeitos no mesmo estilo dos outros, junto com a página de Combos. Mestres mostra o retrato, o que cada um ensina e quanto falta para o próximo prêmio.
- No Status, o Ryu tem os dragões dele: nome, rosto e HP de cada um. Os outros mostram as marcas do grupo, como encontros e maior dano.
- Os ícones e os retratos do menu novo estavam em pixels mesmo com os pacotes em HD instalados. Agora usam os mesmos do resto do jogo.
- As letras e os números em HD ficaram menores, perto do tamanho original, principalmente na batalha. O tamanho é ajustável em Opções > Imagem.
- A câmera pode seguir o mouse sem segurar botão nenhum. É só ligar em Opções > Câmera e controles.
- A plaquinha de defesa conhece mais 16 inimigos desde a primeira luta.

## 0.31

- Itens, Magias, Equipar, Status e Alterar foram refeitos do zero no menu novo. O personagem aparece de corpo inteiro ao lado, e ao trocar de equipamento a tela mostra o antes e o depois de cada atributo.
- Ao abrir e fechar o menu, o original aparecia por um instante antes do novo. Não aparece mais.
- Ao desligar o menu novo dentro das opções, a tela sumia e era preciso fechar às cegas. Agora ela continua no lugar, e F1 abre as opções a qualquer hora.
- Quem instala agora começa com os menus clássicos. O novo é uma escolha, no launcher ou em Opções > Imagem.
- A plaquinha de defesa às vezes não aparecia. O jogo só sabia a hora do golpe depois de ver o inimigo atacar uma vez. Agora ele já conhece vários inimigos, aprende os outros na primeira luta e guarda para as próximas.
- Só golpe físico pode ser aparado, magia não. Alguns golpes pesados não podem ser aparados por ninguém: a plaquinha fica vermelha e avisa "Indefensável".
- As letras de fim de luta, de subir de nível, da loja e da pesca que ainda estavam em pixels foram redesenhadas.
- As letras em alta resolução agora vêm junto com o projeto. Elas foram desenhadas do zero, com uma fonte livre.

## 0.30

- Itens, Magias, Equipar, Status, Alterar e os outros menus agora acompanham o menu novo: o lugar onde você está desfocado ao fundo, painéis escuros com um fio de latão e a escolha em laranja. As falas e a batalha usam o mesmo estilo. Quem prefere o papel do original troca em Opções > Imagem > Estilo das janelas.
- Os botões estavam bagunçados: no menu de opções o que voltava era um, no resto do jogo era outro, e X restaurava o valor padrão sem avisar. Agora o botão que confirma e o que volta são os mesmos em todos os menus, e a tela mostra as letras do controle que você está usando.
- Quem usa controle no estilo Nintendo pode escolher se vale a letra do botão ou o lugar dele, em Opções > Câmera e controles.
- A plaquinha do golpe no tempo certo ficou com metade do tamanho e foi para o alto da tela. Ela cobria os personagens e a animação do golpe.
- As explicações das opções foram reescritas.

## 0.29

- Menu de opções novo, por cima do jogo rodando. São 93 opções em oito páginas, cada uma explicada, e o que você muda aparece na hora. Segurando triângulo o jogo volta à cara do PS1 enquanto você segura. Abre pelo menu, pela tela de título ou com F1.
- Menu de acampamento novo, com os retratos do jogo pixel a pixel, o líder de corpo inteiro e o lugar onde você está desfocado ao fundo.
- Quarto estilo de janela, Brasa, para as falas, as listas e a batalha.
- Tudo isso é opcional. Em Opções > Imagem dá para voltar ao menu do jogo e ao estilo Clássico.
- A caixa do golpe no tempo certo virou uma plaquinha. Uma luz sai de quem ataca e voa até ela, e a plaquinha vai dourando conforme a luz chega perto. Se passa do ponto, ela vira pedra, racha e cai.
- Em tela larga, a lista de golpes a aprender não cobre mais o nome de quem vai jogar.

## 0.28

- A caixa do golpe no tempo certo ficou simples: um quadrado fino com uma espada ou um escudo em traço, e outro quadrado que se fecha sobre ele. Fica dourado quando o tempo é bom e cheio quando é perfeito.
- "Perfeito!", "Bom" e "Errou" usam a letra dos menus e saltam do mesmo jeito que os números de dano.
- O ataque perfeito agora tira 1,2x e o bom 1,1x. Antes eram 1,5x e 1,2x. O número do ataque perfeito sai dourado.
- Os números de dano e de cura ficaram uns 20% menores.

## 0.27

- Lava, fogo e tochas agora iluminam as pedras, o chão e as paredes em volta deles. Quanto mais escuro o lugar, mais a luz aparece.
- A sombra do Escorpião piscava: quando ele abaixava, as patas dividiam a sombra em pedaços e ela virava uma mancha preta por alguns quadros. Olhando os desenhos de luta um a um, o mesmo acontecia com vários outros inimigos e com o próprio Ryu. Corrigido para todos.
- A caixa do golpe no tempo certo foi refeita. Tem uma espada quando você ataca e um escudo quando apara, e quatro cantos que se fecham sobre ela na hora do golpe. No acerto perfeito ela explode em luz, no bom ela responde, e no erro ela racha e cai. A palavra sai pulando letra por letra, como os números de dano.
- Ao abrir o jogo, a tela de título antiga aparecia por um instante antes da nova. Não aparece mais.
- O clique que abre o jogo não pula mais o filme de abertura. Ele só pode ser pulado depois de dois segundos.
- No launcher, o Fou-Lu junta energia enquanto o jogo é preparado. Quando você clica em Jogar, ele solta a energia, vira as costas e vai embora, como faz no jogo quando vence uma luta.

## 0.26

- Tela de título nova, com Ryu e Fou-Lu, e um menu com Continuar, Carregar, Novo jogo, Opções e Sair.
- Continuar abre direto o último save. O Fou-Lu junta força enquanto o jogo carrega e corta a tela ao meio, e o mapa já está atrás do corte. Longe de Continuar ele vai cansando até cair de joelhos.
- O launcher tem o mesmo menu. A preparação e as opções abrem num painel ao lado, e o botão Original abre o jogo com a imagem do PS1, com os mesmos saves.
- O launcher parava logo ao instalar, com "Método não encontrado". Corrigido.

## 0.25

- A barra de vida dos inimigos saía da moldura. Agora fica dentro dela.
- O número do AP ficava encostado na borda da caixa. Agora fica no meio.
- As barras de HP e AP tinham um risco torto quando a tela era ampliada. Corrigido.
- Copas de árvore, arbustos e tufos de grama se mexem com o vento, que vem em rajadas e aumenta na chuva.

## 0.24

- Casas, árvores, muros e pontes agora fazem sombra de verdade no chão e uns nos outros, seguindo o sol do lugar. À noite, na chuva e na neve a sombra enfraquece. Dentro de casa nada muda.
- O retrato do cachorro que ensina combos sumia da caixa de fala em alguns lugares, como em Wyndia. Corrigido.

## 0.23

- Launcher novo: confere o disco, baixa o que falta, monta, atualiza e abre o jogo.
- O som ficava lento nas batalhas. Num monitor de 120 Hz, um quadro atrasado nunca recuperava o tempo perdido: a luta rodava a 52 quadros por segundo e o som acompanhava. Agora o jogo recupera o atraso.
- Dar volume aos personagens levava até 260 ms ao começar uma luta, porque o programa lia de volta a memória da placa de vídeo. Não lê mais.
- A caixa que mostra os golpes a aprender ficava por cima da ajuda das magias e dos itens. Agora ela some quando uma lista abre.
- A barra de rolagem das listas ganhou a mesma moldura das janelas.

## 0.22

- Tudo o que o projeto acrescenta ao jogo agora está em português: as páginas de Extras, Opções, Botões, Mestres e Combos, o cachorro que ensina combos nas cidades e os moradores da Vila do Noritake. As magias usam os nomes do próprio disco.
- Os 374 mapas do jogo foram abertos um por um à procura de defeito. Três lugares (048C, 0817 e 084E) fechavam o jogo quando abertos pelo F10, porque só funcionam dentro da cena deles. O F10 agora avisa em vez de abrir.

## 0.21

- Três estilos de janela: Clássico, Noturno e Limpo, em F10 > Visual.
- O número de HP ficou mais claro, porque sumia em cima da areia.
- A Nina aparecia sem olhos nas batalhas. Corrigido, para ela e para qualquer lutador com olhos dessa cor.
- Na 0.20, um personagem podia piscar para o desenho antigo no meio de um golpe. Corrigido.
- O chão roxo das cenas de dragão, como a da GigaFlama, agora aparece em HD.
- O código passou a existir em arquivos no repositório, e os GIFs de caminhada e batalha foram regravados na velocidade certa.

## 0.20

- Entrar em batalha parava a tela por quase meio segundo, porque todos os personagens eram redesenhados de uma vez. Agora isso é dividido entre os quadros.
- Os menus tremiam ao mover o cursor, por causa da imagem intermediária que o programa cria. Nos menus ela foi desligada.
- A caixa do combo foi redesenhada: moldura, número, "Hits!" e "Dano".

## 0.19

- O jogo ficou mais fluido. Metade dos quadros chegava atrasada, porque o programa esperava a placa de vídeo três vezes por quadro. Agora não espera. Medido numa RTX 5070 com monitor de 120 Hz.
- O jogo agora acompanha o ritmo do monitor. A SDL antiga não sabia fazer isso.
- No F10, um grupo de três sem o Ryu enchia a tela de lixo. De três em diante, o Ryu vai junto.

## 0.18

- A cena do Meteoro parava numa tela preta com a Nina. A opção de pular cenas já vistas confundia o Meteoro com a GigaFlama. Agora cada cena é reconhecida pela magia, e a opção vem desligada.

## 0.17

- Dá para montar o grupo que quiser em F10 > Grupo: Ryu, Nina, Cray, Scias, Ursula e Ershin. O Fou-Lu só entra sozinho.
- As sombras caíam para trás e pareciam pedaços soltos na altura do joelho. Agora caem para o lado, junto com as que já vinham pintadas no chão.
- Cada partida grava um `registro.txt`, que ajuda a achar travadas.
- O caderno de objetivos ficou em português.

## 0.16

- As dezesseis cenas de dragão em HD: GigaFlama, MetaAtaque, TrombaD'Agua, Meteoro, EstrelaCaída, HálitoDragão, KaiserBreath, Devastação, FluxoDeLama, BrisaFresca, Tempestade, MaréCheia, Fulguração, SantoCírculo, Apagador e OndaNegra.
- Para ver qualquer uma: F10 > Batalha > "O próximo Atacar vira", comece uma luta e mande atacar.
- As cenas com fundo pintado no tamanho da tela antiga aparecem em 4:3.
- A luz nos personagens vem do mesmo lado do sol de cada mapa.
- Sumiram os losangos azulados debaixo das árvores em algumas matas do mapa-múndi.
- O círculo preto da troca de mapa cobre a tela larga inteira.

## 0.15

- Todos os ícones de item, magia e equipamento foram redesenhados, e também a barra de vida do inimigo, a ordem dos turnos e a contagem de combo.
- Mais 112 rostos de quem conversa com você, fiéis ao desenho original.
- A vegetação foi repintada em 822 páginas de textura.
- A tela de título ganhou a aquarela de Ch'o Ryong (Grass Dragon).
- O céu da Torre do Vento vai até a borda em tela larga, e o amarelo que vazava atrás de alguns cenários acabou.

## 0.14

- Os personagens ganharam volume, com luz e sombra em degraus de pixel. Dá para regular a força.
- Os buracos brancos no penhasco a caminho de Sarai foram cobertos.
- O anel de conjuração da Nina virou colunas de luz.
- O F10 e os avisos falam português ou inglês.
- A areia no ar ficou mais leve, porque escondia o cenário.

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
