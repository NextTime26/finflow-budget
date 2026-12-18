import React, { useMemo, useRef, useState } from 'react';
import { ActivityIndicator, SafeAreaView, StatusBar, StyleSheet, Text, Pressable, View } from 'react-native';
import { WebView } from 'react-native-webview';

const APP_URL = 'https://finflow-budget-tau.vercel.app/';

const BRANDING = `
(function () {
  var styleId = 'mybudget-native-brand';
  var css = `
    :root {
      --purple: #55D9AE !important;
      --green: #55D9AE !important;
      --bg: #0B151B !important;
      --panel: #17272E !important;
      --panel2: #20343B !important;
      --line: #2C454B !important;
      --text: #F4F8F7 !important;
      --muted: #A2B8B8 !important;
    }
    .hero-balance,.family-hero,.panel,.stat-card,.modal,.nav-item,.account-card,.tx-row,
    .goal-card,.debt-card,.family-member,.settings-card,.category-card {
      border-radius: 20px !important;
    }
    .hero-balance { background: linear-gradient(145deg,#19343B,#203C43) !important; }
    .btn.primary,.mobile-add,.transaction-save { background: linear-gradient(135deg,#62E5B8,#36C99B) !important; color:#06251D !important; }
    .nav-item.active { color:#62E5B8 !important; }
    .stat-symbol.green,.hero-foot span:first-child { color:#62E5B8 !important; }
  `;
  function apply() {
    document.title = 'МойБюджет';
    var old = document.getElementById(styleId);
    if (!old) { old = document.createElement('style'); old.id = styleId; document.head.appendChild(old); }
    old.textContent = css;
    document.querySelectorAll('h1,h2,.brand b,.mobile-brand b,.boot-screen b,.brand-name,.sidebar-brand,.eyebrow').forEach(function (el) {
      if (/FinFlow|Финансы|Бюджет/i.test(el.textContent.trim()) && !el.dataset.myBudgetBrand) {
        el.textContent = 'МойБюджет';
        el.dataset.myBudgetBrand = '1';
      }
    });
    document.querySelectorAll('.brand-mark').forEach(function(el){el.textContent='М';});\n    document.querySelectorAll('.brand small').forEach(function(el){el.textContent='Деньги под контролем';});
  }
  apply();
  new MutationObserver(apply).observe(document.documentElement,{childList:true,subtree:true});
  true;
})();
`;

export default function App() {
  const web = useRef<WebView>(null);
  const [loading,setLoading] = useState(true);
  const [failed,setFailed] = useState(false);
  const injected = useMemo(() => BRANDING, []);
  return (
    <SafeAreaView style={styles.safe}>
      <StatusBar barStyle="light-content" backgroundColor="#0B151B" />
      {failed ? (
        <View style={styles.error}>
          <Text style={styles.title}>Не удалось открыть МойБюджет</Text>
          <Text style={styles.note}>Проверь интернет и попробуй ещё раз.</Text>
          <Pressable style={styles.button} onPress={() => {setFailed(false);setLoading(true);web.current?.reload();}}>
            <Text style={styles.buttonText}>Повторить</Text>
          </Pressable>
        </View>
      ) : (
        <View style={styles.webWrap}>
          <WebView
            ref={web}
            source={{uri:APP_URL}}
            style={styles.web}
            originWhitelist={['https://*']}
            javaScriptEnabled
            domStorageEnabled
            sharedCookiesEnabled
            thirdPartyCookiesEnabled
            allowsBackForwardNavigationGestures
            setSupportMultipleWindows={false}
            pullToRefreshEnabled
            injectedJavaScript={injected}
            onLoadStart={() => setLoading(true)}
            onLoadEnd={() => setLoading(false)}
            onError={() => {setLoading(false);setFailed(true);}}
            onHttpError={(event) => {if(event.nativeEvent.statusCode>=500){setLoading(false);setFailed(true);}}}
          />
          {loading && <View pointerEvents="none" style={styles.loading}>
            <View style={styles.mark}><Text style={styles.markText}>М</Text></View>
            <Text style={styles.title}>МойБюджет</Text>
            <ActivityIndicator color="#62E5B8" size="small" />
          </View>}
        </View>
      )}
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  safe:{flex:1,backgroundColor:'#0B151B'},
  webWrap:{flex:1,backgroundColor:'#0B151B'},
  web:{flex:1,backgroundColor:'#0B151B'},
  loading:{...StyleSheet.absoluteFillObject,alignItems:'center',justifyContent:'center',gap:14,backgroundColor:'#0B151B'},
  mark:{width:58,height:58,borderRadius:20,backgroundColor:'#1C3C40',alignItems:'center',justifyContent:'center'},
  markText:{fontSize:28,fontWeight:'900',color:'#62E5B8'},
  title:{fontSize:20,fontWeight:'800',color:'#F4F8F7'},
  note:{fontSize:14,color:'#A2B8B8',textAlign:'center',marginTop:8},
  error:{flex:1,alignItems:'center',justifyContent:'center',padding:28,backgroundColor:'#0B151B'},
  button:{marginTop:22,backgroundColor:'#62E5B8',borderRadius:16,paddingHorizontal:28,paddingVertical:14},
  buttonText:{fontWeight:'800',color:'#06251D'}
});
