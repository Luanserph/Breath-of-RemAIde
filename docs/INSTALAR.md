# Instalar

[English](INSTALL.md)

O launcher faz tudo: confere o seu disco, baixa o que falta, monta o jogo e abre.

<p align="center"><img src="img/launcher.jpg" alt="O launcher do Breath of Embers, com a preparação aberta" width="80%"></p>

## O que você precisa

- Windows 10 ou 11 de 64 bits.
- Sua cópia de **Breath of Fire IV de PS1, versão americana** (SLUS-01324), em `.bin`. Um `.iso` não serve, porque perde o som e o filme.
- 12 GB livres no disco e, de preferência, 16 GB de memória.
- Placa de vídeo com Vulkan 1.3. Sem ela o jogo abre, mas sem o acabamento HD-2D.

## Instalar

1. Baixe este repositório em **Code > Download ZIP** e extraia a pasta inteira, fora de Arquivos de Programas.
2. Abra o **Breath of Embers.exe**. Se o Windows mostrar "O Windows protegeu o computador", clique em **Mais informações** e em **Executar assim mesmo**: o launcher não tem assinatura paga. O código dele está em [`launcher/`](../launcher).
3. Clique em **Escolher o disco** e aponte para o seu `.bin`. O arquivo só é lido, nunca alterado.
4. Clique em **Preparar o jogo**.

Na primeira vez ele baixa o Odin (143 MB) e o compilador gratuito da Microsoft (uns 2 GB). O Windows pede permissão para o segundo. Depois monta o jogo, o que leva de 5 a 20 minutos. Da segunda vez em diante, é só abrir e clicar em **Jogar**.

O jogo é montado no seu PC porque o programa dele nasce do seu disco. Por isso ele não pode vir pronto aqui.

## Opções

Em **Opções** dá para mudar tela cheia, resolução, efeitos e estilo dos menus antes de abrir o jogo. O botão **Original**, embaixo, abre com a imagem do PS1. Os saves são os mesmos nos dois.

## Atualizar

Baixe a versão nova, extraia por cima da antiga e abra o launcher. O botão vira **Atualizar**. Saves, fotos e ajustes ficam.

## Se der errado

O launcher diz em **Preparação** o que aconteceu e o que fazer. Se não bastar, clique em **Ver registro** e mande o `instalacao.txt` numa issue. A causa mais comum é falta de memória: feche o navegador e tente de novo.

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
