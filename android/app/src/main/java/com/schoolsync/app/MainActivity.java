package com.schoolsync.app;

import android.app.AlertDialog;
import android.app.Activity;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.view.Menu;
import android.view.MenuItem;
import android.webkit.CookieManager;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.TextView;
import android.view.Gravity;

public class MainActivity extends Activity {
    private static final String PREFS = "schoolsync_app";
    private static final String SERVER_URL = "server_url";
    private static final String DEFAULT_SERVER_URL = "http://10.102.130.192:5000/";
    private WebView webView;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        webView = new WebView(this);
        FrameLayout container = new FrameLayout(this);
        container.addView(webView, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT));

        TextView serverButton = new TextView(this);
        serverButton.setText("Server");
        serverButton.setTextColor(0xffffffff);
        serverButton.setPadding(28, 18, 28, 18);
        serverButton.setBackgroundColor(0xcc0b1f3a);
        serverButton.setOnClickListener(view -> showServerDialog(false));
        FrameLayout.LayoutParams buttonParams = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT);
        buttonParams.gravity = Gravity.BOTTOM | Gravity.END;
        buttonParams.bottomMargin = 28;
        buttonParams.rightMargin = 28;
        container.addView(serverButton, buttonParams);
        setContentView(container);

        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setDatabaseEnabled(true);
        settings.setUseWideViewPort(true);
        settings.setLoadWithOverviewMode(false);
        settings.setAllowFileAccess(true);
        settings.setAllowContentAccess(true);
        settings.setSupportZoom(true);
        settings.setBuiltInZoomControls(true);
        settings.setDisplayZoomControls(false);

        CookieManager.getInstance().setAcceptCookie(true);
        CookieManager.getInstance().setAcceptThirdPartyCookies(webView, true);

        webView.setWebViewClient(new WebViewClient());
        webView.setWebChromeClient(new WebChromeClient());

        String savedUrl = getPreferences().getString(SERVER_URL, "");
        if (savedUrl.isEmpty()
                || savedUrl.contains("127.0.0.1")
                || savedUrl.contains("localhost")) {
            savedUrl = DEFAULT_SERVER_URL;
            getPreferences().edit().putString(SERVER_URL, savedUrl).apply();
        }
        if (savedUrl.isEmpty()) {
            showServerDialog(true);
        } else {
            webView.loadUrl(normalizeUrl(savedUrl));
        }
    }

    private SharedPreferences getPreferences() {
        return getSharedPreferences(PREFS, MODE_PRIVATE);
    }

    private String normalizeUrl(String url) {
        String value = url.trim();
        if (!value.startsWith("http://") && !value.startsWith("https://")) {
            value = "http://" + value;
        }
        if (!value.endsWith("/")) {
            value = value + "/";
        }
        return value;
    }

    private void showServerDialog(boolean required) {
        EditText input = new EditText(this);
        input.setHint("http://server-ip:5000");
        String currentUrl = getPreferences().getString(SERVER_URL, "");
        input.setText(currentUrl.contains("127.0.0.1") || currentUrl.contains("localhost")
                ? DEFAULT_SERVER_URL
                : currentUrl);

        AlertDialog.Builder builder = new AlertDialog.Builder(this)
                .setTitle("SchoolSync Server")
                .setMessage("Enter the SchoolSync server address.")
                .setView(input)
                .setPositiveButton("Connect", (dialog, which) -> {
                    String url = input.getText().toString().trim();
                    if (url.isEmpty()) {
                        showServerDialog(required);
                        return;
                    }
                    getPreferences().edit().putString(SERVER_URL, normalizeUrl(url)).apply();
                    webView.loadUrl(normalizeUrl(url));
                });

        if (!required) {
            builder.setNegativeButton("Cancel", null);
        }

        builder.setCancelable(!required).show();
    }

    @Override
    public boolean onCreateOptionsMenu(Menu menu) {
        menu.add(0, 1, 0, "Server settings");
        return true;
    }

    @Override
    public boolean onOptionsItemSelected(MenuItem item) {
        if (item.getItemId() == 1) {
            showServerDialog(false);
            return true;
        }
        return super.onOptionsItemSelected(item);
    }

    @Override
    public void onBackPressed() {
        if (webView.canGoBack()) {
            webView.goBack();
        } else {
            super.onBackPressed();
        }
    }

    @Override
    protected void onDestroy() {
        webView.destroy();
        super.onDestroy();
    }
}
