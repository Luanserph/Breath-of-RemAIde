// As opcoes que o launcher mostra: linhas do bof4.ini do jogo, lidas e gravadas
// sem tocar no resto do arquivo. "Original" abre o jogo com outro ini, em que
// tudo o que muda a imagem vem desligado; os saves sao os mesmos.
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

class Ajuste {
	public string Secao, Chave, Pt, En, Valor;
	public string[] Valores, NomesPt, NomesEn;
	public string Nome { get { int i = Array.IndexOf(Valores, Valor); return i < 0 ? Valor : (Idioma.Pt ? NomesPt : NomesEn)[i]; } }
	public void Passo(int d) { int n = Valores.Length, i = Array.IndexOf(Valores, Valor); Valor = Valores[i < 0 ? 0 : (i + d + n) % n]; }
}

partial class Motor {
	string Port { get { return Path.Combine(Jogo, "port"); } }
	string IniRemaster { get { return Path.Combine(Port, "bof4.ini"); } }
	string IniOriginal { get { return Path.Combine(Port, "original.ini"); } }
	string MarcaOriginal { get { return Path.Combine(Jogo, ".original"); } }
	string Ini { get { return Original ? IniOriginal : IniRemaster; } }
	public bool TemAjustes { get { return VersaoInstalada != "" && File.Exists(Ini); } }

	public bool Original {
		get { return File.Exists(MarcaOriginal); }
		set {
			try {
				if (!value) { File.Delete(MarcaOriginal); return; }
				if (!File.Exists(IniOriginal)) File.WriteAllText(IniOriginal, OriginalPadrao());
				File.WriteAllText(MarcaOriginal, "");
			} catch (IOException e) { AnotaErro(e); } catch (UnauthorizedAccessException e) { AnotaErro(e); }
		}
	}

	string OriginalPadrao() {
		var b = new StringBuilder("; O jogo com a imagem do PS1. Aberto pelo launcher em \"Original\".\r\n[window]\r\n");
		b.Append("detail = 1\r\nwidescreen = false\r\nfullscreen = " + (Le(IniRemaster, "window", "fullscreen") ?? "false") + "\r\n");
		foreach (string k in new[] { "smooth_motion", "smooth_effects", "smooth_textures", "bloom_effects", "depth_of_field", "color_grade", "vignette", "cast_shadows", "hd2d", "hd_art", "hd_sprites", "hd_maps", "hd_movie", "particles", "light_shafts", "ambient_occlusion", "water", "hit_effects" }) b.Append(k + " = false\r\n");
		b.Append("\r\n[camera]\r\nthird_person = false\r\n");
		string l = Le(IniRemaster, "text", "language");
		if (l != null) b.Append("\r\n[text]\r\nlanguage = " + l + "\r\n");
		return b.ToString();
	}

	static readonly string[] SimNao = { "true", "false" }, LigaPt = { "Ligada", "Desligada" }, LigaEn = { "On", "Off" };
	static Ajuste Chave(string secao, string chave, string pt, string en, string padrao, string[] v = null, string[] npt = null, string[] nen = null) {
		return new Ajuste { Secao = secao, Chave = chave, Pt = pt, En = en, Valor = padrao, Valores = v ?? SimNao, NomesPt = npt ?? LigaPt, NomesEn = nen ?? LigaEn };
	}

	public List<Ajuste> Ajustes() {
		string[] ligadosPt = { "Ligado", "Desligado" }, ligadosPl = { "Ligados", "Desligados" };
		var l = new List<Ajuste> {
			Chave("window", "fullscreen", "Tela cheia", "Full screen", "false"),
			Chave("window", "widescreen", "Tela larga (16:9)", "Widescreen (16:9)", "true"),
			Chave("window", "detail", "Resolução da cena", "Scene resolution", "2", new[] { "1", "2", "4" }, new[] { "Do PS1", "2 vezes", "4 vezes" }, new[] { "PS1", "2 times", "4 times" }),
			Chave("window", "smooth_motion", "Movimento em 60 fps", "60 fps motion", "false", null, ligadosPt),
			Chave("window", "hd2d", "Efeitos HD-2D", "HD-2D effects", "true", null, ligadosPl),
			Chave("window", "hud", "Janelas e menus", "Windows and menus", "classic", new[] { "classic", "night", "clear", "ember" }, new[] { "Clássico", "Noturno", "Limpo", "Brasa" }, new[] { "Classic", "Night", "Clear", "Ember" }),
			Chave("camera", "third_person", "Câmera em 3ª pessoa", "Third-person camera", "true"),
			Chave("text", "language", "Textos do remake", "Remake's own texts", "auto", new[] { "auto", "pt", "en" }, new[] { "Do Windows", "Português", "Inglês" }, new[] { "Windows'", "Portuguese", "English" }),
		};
		foreach (var a in l) { string v = Le(Ini, a.Secao, a.Chave); if (v != null) a.Valor = v.ToLowerInvariant(); }
		return l;
	}

	static string Limpa(string l) { int i = l.IndexOf(';'); return (i >= 0 ? l.Substring(0, i) : l).Trim(); }

	// O valor de uma chave, ou null.
	static string Le(string ini, string secao, string chave) {
		string onde = "";
		string[] ls; try { ls = File.ReadAllLines(ini); } catch (IOException) { return null; } catch (UnauthorizedAccessException) { return null; }
		foreach (string bruta in ls) {
			string l = Limpa(bruta);
			if (l.StartsWith("[") && l.EndsWith("]")) { onde = l.Substring(1, l.Length - 2).Trim(); continue; }
			int i = l.IndexOf('=');
			if (i > 0 && onde == secao && l.Substring(0, i).Trim() == chave) return l.Substring(i + 1).Trim();
		}
		return null;
	}

	public void Guarda(Ajuste a) {
		try {
			var ls = new List<string>(File.ReadAllLines(Ini)); string onde = "", nova = a.Chave + " = " + a.Valor; int fim = -1;
			for (int k = 0; k < ls.Count; k++) {
				string l = Limpa(ls[k]);
				if (l.StartsWith("[") && l.EndsWith("]")) { onde = l.Substring(1, l.Length - 2).Trim(); if (onde == a.Secao) fim = k; continue; }
				int i = l.IndexOf('=');
				if (onde != a.Secao || i <= 0) continue;
				fim = k;
				if (l.Substring(0, i).Trim() == a.Chave) { ls[k] = nova; File.WriteAllLines(Ini, ls); return; }
			}
			if (fim >= 0) ls.Insert(fim + 1, nova); else { ls.Add(""); ls.Add("[" + a.Secao + "]"); ls.Add(nova); }
			File.WriteAllLines(Ini, ls);
		} catch (IOException e) { AnotaErro(e); } catch (UnauthorizedAccessException e) { AnotaErro(e); }
	}

	public void Joga() {
		var p = new System.Diagnostics.ProcessStartInfo(Exe) { WorkingDirectory = Port, UseShellExecute = false };
		if (Original) p.EnvironmentVariables["BOF4_CONFIG"] = "original.ini";
		System.Diagnostics.Process.Start(p);
	}
}
