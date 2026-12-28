package app.lifehub.mobile

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WebViewOriginPolicyTest {
    @Test
    fun allowsOnlyLifeHubAssetPages() {
        assertTrue(isTrustedLifeHubUrl("file:///android_asset/www/index.html"))
        assertTrue(isTrustedLifeHubUrl("file:///android_asset/www/settings.html"))
    }

    @Test
    fun rejectsRemoteAndUntrustedSchemes() {
        assertFalse(isTrustedLifeHubUrl("https://example.com/"))
        assertFalse(isTrustedLifeHubUrl("http://example.com/"))
        assertFalse(isTrustedLifeHubUrl("file:///data/local/tmp/evil.html"))
        assertFalse(isTrustedLifeHubUrl("javascript:alert(1)"))
    }

    @Test
    fun rejectsPathTraversal() {
        assertFalse(isTrustedLifeHubUrl("file:///android_asset/www/../secret"))
        assertFalse(isTrustedLifeHubUrl("file:///android_asset/www/%2e%2e/secret"))
    }
}
