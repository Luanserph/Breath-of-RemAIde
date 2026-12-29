# Instalar

[English](INSTALL.md)

Não precisa saber programar. Você aponta o seu disco, clica em um botão e espera. O launcher baixa o que falta, monta o jogo no seu PC e abre.

<p align="center"><img src="img/instalar.jpg" alt="Os quatro passos no launcher: escolher o disco, preparar o jogo, esperar montar e jogar" width="100%"></p>

## Antes de começar

Confira se você tem:

- [ ] **Windows 10 ou 11 de 64 bits.**
- [ ] **Breath of Fire IV de PS1, versão americana** (o código do disco é SLUS-01324), em um arquivo `.bin`.
- [ ] **14 GB livres** no disco. De preferência, 16 GB de memória.
- [ ] **Internet**, só na primeira vez. São uns 2 GB.
- [ ] **Placa de vídeo com Vulkan 1.3.** Sem ela o jogo abre, mas sem o visual HD-2D. Se a sua for de 2016 para cá, atualize o driver e deve servir.

As versões da GOG e da Steam não servem, porque são outro programa. Um `.iso` também não serve, porque perde o som e o filme.

**Tem o disco e não tem o `.bin`?** Coloque o CD no leitor e use um programa como o [ImgBurn](https://www.imgburn.com), na opção de criar imagem a partir do disco. Ele grava um `.bin` e um `.cue`. Guarde os dois juntos.

## Passo a passo

**1. Baixe.** Pegue o arquivo `Windows-x64.zip` em [Releases](https://github.com/Luanserph/Breath-of-RemAIde/releases/latest). Se não houver nenhum lá, use o botão verde **Code > Download ZIP** na página do projeto.

**2. Extraia.** Clique com o botão direito no `.zip` e escolha **Extrair tudo**. Use uma pasta comum, como `C:\Jogos\BreathOfEmbers`. Não abra de dentro do `.zip` e não coloque em Arquivos de Programas.

**3. Abra o `Breath of Embers.exe`.** O Windows pode mostrar uma tela azul dizendo "O Windows protegeu o computador". Clique em **Mais informações** e depois em **Executar assim mesmo**. Isso aparece porque o launcher não tem assinatura paga. O código dele está em [`launcher/`](../launcher), para quem quiser conferir.

**4. Clique em Escolher o disco** e selecione o seu `.bin`. O launcher confere na hora se é a versão certa e avisa se não for. O seu arquivo só é lido, nunca alterado.

**5. Clique em Preparar o jogo** e espere. Na primeira vez acontece isto, nesta ordem:

| Etapa | O que é | Quanto |
|---|---|---|
| Odin | a linguagem em que o remake é escrito | 143 MB |
| Compilador da Microsoft | gratuito, instalado uma vez só. **O Windows pede a sua permissão: clique em Sim** | uns 2 GB |
| Montar o jogo | feito no seu PC, a partir do seu disco | 5 a 20 minutos |
| Artes em HD | cenários, retratos e filme do seu disco, refeitos na sua placa de vídeo. Baixa 45 MB | 15 minutos a 1 hora |

O PC pode ficar lento enquanto monta. Dá para parar e continuar depois de onde estava. As artes em HD são a última etapa: se quiser jogar antes, clique em **Parar** e depois em **Jogar**. Para retomar, use **Continuar as artes HD**.

**6. Clique em Jogar.** Da próxima vez, é só abrir o launcher e clicar em Jogar.

> **Por que não vem pronto?** O programa do jogo nasce do seu disco, e ele é da Capcom. Por isso não dá para distribuir o jogo montado nem as artes dele, só a ferramenta que faz os dois.

## Primeira vez no jogo

- **Controle:** ligue antes de abrir. PlayStation, Xbox e Switch Pro funcionam direto. No teclado, dá para ver e trocar os botões em **Opções**, no menu do acampamento.
- **Opções:** no menu do acampamento, em **Opções > Extras**. São todas opcionais.
- **Câmera e visão:** em Extras dá para abrir a visão do campo e da batalha, se achar tudo muito perto.
- **Cara de PS1:** o botão **Original**, embaixo no launcher, abre com a imagem antiga. Os saves são os mesmos.

## Se der errado

O launcher diz em **Preparação** o que aconteceu e o que fazer. Os casos mais comuns:

| O que aparece | O que fazer |
|---|---|
| "Esta imagem não serve" | O arquivo é um `.iso` ou está incompleto. Copie o disco de novo em `.bin` |
| "Este disco é o SLES..." ou outro código | É a versão de outra região. Precisa ser a americana |
| "O programa dele foi modificado" | A imagem tem um patch que muda o jogo. Traduções que só mexem nos textos funcionam |
| Faltou memória ao montar | Feche o navegador e outros programas e clique de novo |
| As artes em HD não saíram | O jogo funciona sem elas. Atualize o driver da placa de vídeo e clique em **Fazer as artes em HD** |
| O jogo abre sem o visual novo | Atualize o driver da placa de vídeo. O F7 mostra qual placa está em uso |
| O antivírus bloqueou | Libere a pasta do jogo e clique de novo |

Não resolveu? Clique em **Ver registro** e mande o arquivo `instalacao.txt` em uma [issue](https://github.com/Luanserph/Breath-of-RemAIde/issues). Conte onde parou.

## Atualizar

Baixe a versão nova, extraia por cima da pasta antiga e abra o launcher. O botão vira **Atualizar**. Saves, fotos e ajustes ficam como estão.

## Desinstalar

Apague a pasta. Se quiser guardar os saves, copie antes os arquivos `bof4_slot1.mcd` e `bof4_slot2.mcd`, que ficam em `bof4-recomp\port`. O compilador da Microsoft sai pelo **Aplicativos instalados** do Windows, com o nome Visual Studio Build Tools.

## Pelo RecompLauncher

O projeto traz o arquivo `recomplauncher.json`. Se você usa o [RecompLauncher](https://recomplauncher.com), ele pede o disco e abre o nosso launcher na primeira vez, para montar o jogo. Depois disso, o Jogar entra direto. Este caminho ainda não foi testado dentro dele. Se usar, conte como foi.

## Sem o launcher

Com o [Odin dev-2026-10](https://github.com/odin-lang/Odin/releases/tag/dev-2026-10) e o Visual Studio Build Tools (C++) instalados, siga o [`fonte/README.md`](../fonte/README.md) a partir da pasta `fonte`.

## Idioma

O texto do jogo vem do seu disco. Com o disco americano original, o jogo fica em inglês. Com uma imagem que já tenha a tradução de fã em português aplicada, fica em português, desde que o executável seja o americano original.

## Teclas

| Tecla | O que faz |
|---|---|
| F6 | começa uma batalha, andando pelo campo |
| F7 | mostra a placa em uso e as imagens por segundo |
| F8 | avanço rápido |
| F9 | modo foto |
| F10 | modo debug |
| F11 | tela cheia |

## Voltar ao original

Tudo liga e desliga em **F10 > Visual** ou, no menu do acampamento, em **Opções > Extras** (Setting, no disco em inglês). Os mesmos ajustes ficam em `port\bof4.ini`:

```ini
[window]
detail = 1            ; resolução do PS1 (1), dobro (2) ou quádruplo (4)
widescreen = false    ; 4:3
hd2d = false          ; luz, partículas, água e foco
hd_sprites = false    ; sprites originais
hd_maps = false
hd_art = false
hit_effects = false

[camera]
third_person = false  ; câmera original
```

## Cuidado

Depois de usar o modo debug, não salve por cima do seu jogo: a história pode ficar inconsistente.
