package pl.tvml.panel.start

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Natywny edytor nie może psuć artykułów: nietknięta treść wraca co do znaku, poprawka zmienia tylko swój akapit. */
class TrescTest {
    private val probki = listOf(
        "<p>A <b>b <i>c</i></b> d</p>\n<p>Ala &amp; kot&nbsp;x &lt;tag&gt;</p>",
        "tekst bez akapitu<br><br>drugi",
        "pierwszy\n\ndrugi <strong>x</strong>\n\ntrzeci",
        "<ul>\n<li>a</li>\n<li>b <a href=\"x?a=1&amp;b=2\">l</a></li>\n</ul><ul><li>c</li></ul>",
        "<ul><li>a<ul><li>b</li></ul></li></ul>",
        "<p>a<p>b</p>", "<div>x", "</p>", "<p>5 < 6 & 7 > 3</p>",
        "<div class=\"w\"><p>a</p><h2>b</h2></div><blockquote class=\"twitter-tweet\"><p>t</p></blockquote><script async src=\"x\"></script>",
        "<p><img src=\"a.jpg\"></p><p></p><p><br></p>",
        "<!-- wp:paragraph -->\n<p>x</p>\n<!-- /wp:paragraph -->",
        "<p>&foobar; x</p>", "<p title=\"a>b\">x</p>", "<P>Duże</P>", "", "  \n",
        "<table><tr><td>1</td></tr></table>\n<p>po</p>",
    )

    private fun popraw(html: String, akapit: Int, dopisek: String): String {
        val b = Tresc.rozloz(html)
        val t = b.filterIsInstance<Blok.Tekst>().first()
        t.nowe = t.stare.mapIndexed { i, a -> if (i == akapit) a.kopia(k = a.k.dropLast(1) + a.k.last().let { it.copy(t = it.t + dopisek) }) else a.kopia() }
        return Tresc.zloz(b)
    }

    @Test fun nietknietaTrescBezZmian() = probki.forEach { h ->
        val b = Tresc.rozloz(h)
        assertEquals(h, Tresc.zloz(b))
        b.filterIsInstance<Blok.Tekst>().forEach { it.nowe = it.stare.map { a -> a.kopia() } }
        assertEquals(h, Tresc.zloz(b))
    }

    @Test fun poprawkaJednegoAkapitu() {
        assertEquals("<p class=\"x\">a!</p>\n<p>b&nbsp;&amp; <em>c</em></p>", popraw("<p class=\"x\">a</p>\n<p>b&nbsp;&amp; <em>c</em></p>", 0, "!"))
        assertEquals("pierwszy\n\n<p>drugi!</p>\ntrzeci", popraw("pierwszy\n\ndrugi\n\ntrzeci", 1, "!"))
        assertEquals("<ul><li>a</li><li>b!</li></ul>\n", popraw("<ul>\n<li>a</li>\n<li>b</li>\n</ul>", 1, "!"))
        assertEquals("<p>a &lt;b&gt;</p>\n", popraw("<p>a</p>", 0, " <b>"))
    }

    @Test fun staleBloki() {
        val b = Tresc.rozloz("<p>a</p><figure><img src=\"/u/1.jpg\" alt=\"x\"></figure><p>b</p>")
        assertEquals(3, b.size)
        val s = b[1] as Blok.Staly
        assertEquals(listOf("/u/1.jpg"), Tresc.zdjecia(s.raw))
        assertEquals("<figure><img alt=\"Rynek &quot;A&quot;\" src=\"/u/1.jpg\"></figure>", Tresc.zOpisem(s.raw, "Rynek \"A\""))
        assertEquals("Rynek \"A\"", Tresc.opisZdjecia(Tresc.zOpisem(s.raw, "Rynek \"A\"")))
    }

    @Test fun linki() {
        assertEquals("<a href=\"https://tvml.pl\">", Tresc.link("tvml.pl"))
        assertEquals("<a href=\"https://x.pl/?a=1&amp;b=2\">", Tresc.link(" https://x.pl/?a=1&b=2 "))
        assertTrue(Tresc.link("javascript:alert(1)") == null)
    }
}
