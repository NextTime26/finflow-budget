import React, { useCallback, useEffect, useMemo, useState } from 'react';
import {
  ActivityIndicator, Alert, KeyboardAvoidingView, Modal, Platform, Pressable,
  SafeAreaView, ScrollView, StatusBar, StyleSheet, Text, TextInput, View,
} from 'react-native';
import type { Session } from '@supabase/supabase-js';
import { supabase } from './src/lib/supabase';

type Tx = { id:string; title:string; amount:number; type:'income'|'expense'; category:string; accountId:string; date:string; createdBy?:string|null; createdByName?:string };
type Account = { id:string; name:string; type?:string; balance:number; color?:string };
type Debt = { id:string; name:string; balance:number; rate:number; payment:number };
type Category = { name:string; type:'income'|'expense'; icon:string; color:string };
type AppState = { settings:{currency:string;language:string;theme:string;hideBalances:boolean}; categories:Category[]; accounts:Account[]; transactions:Tx[]; goals:any[]; debts:Debt[]; budget:number; family:any; plan:string; profile:{name:string;email:string} };
const C = { bg:'#0B1018', surface:'#141F2D', surface2:'#19283A', border:'#26374A', text:'#F1F5FA', muted:'#8FA2B7', purple:'#A6AEFF', green:'#62D6B2', red:'#FF8999', gold:'#EDC77D' };
const defaultCategories:Category[] = [
  {name:'Зарплата',type:'income',icon:'💼',color:C.green},{name:'Дополнительный доход',type:'income',icon:'✨',color:C.purple},
  {name:'Продукты',type:'expense',icon:'🥑',color:C.green},{name:'Кафе и доставка',type:'expense',icon:'🥡',color:C.gold},
  {name:'Транспорт',type:'expense',icon:'🚕',color:C.purple},{name:'Жильё',type:'expense',icon:'🏠',color:C.red},
  {name:'Здоровье',type:'expense',icon:'✚',color:C.green},{name:'Покупки',type:'expense',icon:'🛍️',color:C.purple},
  {name:'Подписки',type:'expense',icon:'📱',color:C.gold},{name:'Развлечения',type:'expense',icon:'🎟️',color:C.red},
  {name:'Переводы',type:'expense',icon:'↗',color:C.purple},{name:'Другое',type:'expense',icon:'•',color:C.muted},
];
const today = () => { const d=new Date(); return `${d.getFullYear()}-${String(d.getMonth()+1).padStart(2,'0')}-${String(d.getDate()).padStart(2,'0')}`; };
const fresh = ():AppState => ({settings:{currency:'RUB',language:'ru',theme:'dark',hideBalances:false},categories:defaultCategories,accounts:[{id:'cash',name:'Основной счёт',type:'cash',balance:0,color:C.purple}],transactions:[],goals:[],debts:[],budget:0,family:null,plan:'free',profile:{name:'Мой бюджет',email:''}});
const money = (value:number,currency='RUB') => new Intl.NumberFormat('ru-RU',{style:'currency',currency,maximumFractionDigits:0}).format(Number(value)||0);
const uid = () => `${Date.now()}-${Math.random().toString(16).slice(2)}`;

function PrimaryButton({title,onPress,light=false}: {title:string;onPress:()=>void;light?:boolean}) {
  return <Pressable onPress={onPress} style={[styles.primaryButton,light&&styles.lightButton]}><Text style={[styles.primaryButtonText,light&&styles.lightButtonText]}>{title}</Text></Pressable>;
}
function Field({label,value,onChangeText,placeholder,keyboardType='default'}:any) {
  return <View style={styles.fieldWrap}><Text style={styles.fieldLabel}>{label}</Text><TextInput value={value} onChangeText={onChangeText} placeholder={placeholder} placeholderTextColor={C.muted} keyboardType={keyboardType} style={styles.input}/></View>;
}
function Stat({label,value,color}: {label:string;value:string;color:string}) {
  return <View style={styles.stat}><Text style={styles.muted}>{label}</Text><Text style={[styles.statValue,{color}]}>{value}</Text></View>;
}
export default function App() {
  const [session,setSession]=useState<Session|null>(null);
  const [booting,setBooting]=useState(true);
  const [busy,setBusy]=useState(false);
  const [email,setEmail]=useState('');
  const [password,setPassword]=useState('');
  const [signUp,setSignUp]=useState(false);
  const [data,setData]=useState<AppState>(fresh);
  const [page,setPage]=useState('home');
  const [modal,setModal]=useState(false);
  const [txType,setTxType]=useState<'expense'|'income'>('expense');
  const [amount,setAmount]=useState('');
  const [title,setTitle]=useState('');
  const [category,setCategory]=useState('Продукты');
  const [txDate,setTxDate]=useState(today());
  const [search,setSearch]=useState('');
  const [familyMembers,setFamilyMembers]=useState<any[]>([]);
  const [saving,setSaving]=useState(false);

  const refresh = useCallback(async (active:Session) => {
    if(!supabase) return;
    const sub=await supabase.from('finflow_subscriptions').select('plan,status,current_period_end').eq('user_id',active.user.id).maybeSingle();
    const activePlan=sub.data?.status==='active'&&(!sub.data.current_period_end||new Date(sub.data.current_period_end)>new Date())?sub.data.plan:'free';
    const member=await supabase.from('finflow_household_members').select('household_id,role,permissions,display_name,email').eq('user_id',active.user.id).limit(1).maybeSingle();
    if(member.data?.household_id) {
      const h=await supabase.from('finflow_households').select('id,name,owner_id').eq('id',member.data.household_id).single();
      if(h.error) throw h.error;
      if(!h.data) throw new Error('Семейное пространство не найдено.');
      const vault=await supabase.rpc('get_finflow_household_state',{p_household_id:member.data.household_id});
      if(vault.error) throw vault.error;
      const canRead=active.user.id===h.data.owner_id||member.data.permissions?.view_member_budgets===true||member.data.permissions?.manage_tasks===true;
      let query=supabase.from('finflow_household_members').select('user_id,role,permissions,display_name,email').eq('household_id',member.data.household_id);
      if(!canRead) query=query.eq('user_id',active.user.id);
      const members=await query;
      setFamilyMembers((members.data||[]).map((m:any)=>({id:m.user_id,name:m.display_name||m.email||'Участник',email:m.email,role:m.role,permissions:m.permissions})));
      const personal=await supabase.from('finflow_member_categories').select('categories').eq('household_id',h.data.id).eq('user_id',active.user.id).maybeSingle();
      const next={...fresh(),...(vault.data||{}),family:{id:h.data.id,name:h.data.name,ownerId:h.data.owner_id},plan:activePlan,profile:{name:member.data.display_name||active.user.email?.split('@')[0]||'Мой бюджет',email:active.user.email||''}};
      if(Array.isArray(personal.data?.categories)) next.categories=personal.data.categories;
      setData(next);
      return;
    }
    setFamilyMembers([]);
    const vault=await supabase.from('user_vault').select('state').eq('user_id',active.user.id).maybeSingle();
    if(vault.error) throw vault.error;
    const next={...fresh(),...(vault.data?.state||{}),plan:activePlan};
    next.profile={...next.profile,email:active.user.email||'',name:next.profile?.name||active.user.email?.split('@')[0]||'Мой бюджет'};
    setData(next);
    if(!vault.data?.state) await supabase.rpc('save_finflow_user_state',{p_state:next});
  },[]);

  useEffect(()=>{
    let alive=true;
    const start=async()=>{
      if(!supabase){setBooting(false);return;}
      const {data:auth}=await supabase.auth.getSession();
      if(!alive)return;
      setSession(auth.session);
      if(auth.session){try{await refresh(auth.session);}catch(e:any){Alert.alert('Не удалось загрузить FinFlow',e.message||'Попробуй ещё раз.');}}
      setBooting(false);
    };
    start();
    const {data:listener}=supabase?.auth.onAuthStateChange((_event,next)=>{
      setSession(next);
      if(next) refresh(next).catch((e:any)=>Alert.alert('Ошибка загрузки',e.message||''));
      else {setData(fresh());setFamilyMembers([]);}
    })||{data:{subscription:{unsubscribe:()=>{}}}};
    return ()=>{alive=false;listener.subscription.unsubscribe();};
  },[refresh]);

  const persist = useCallback(async (next:AppState) => {
    if(!supabase||!session) throw new Error('Сначала войди в аккаунт.');
    if(next.family?.id){
      const {error}=await supabase.rpc('save_finflow_household_state',{p_household_id:next.family.id,p_state:next});
      if(error) throw error;
      const {error:catError}=await supabase.from('finflow_member_categories').upsert({household_id:next.family.id,user_id:session.user.id,categories:next.categories||[],updated_at:new Date().toISOString()},{onConflict:'household_id,user_id'});
      if(catError) console.warn(catError.message);
    } else {
      const {error}=await supabase.rpc('save_finflow_user_state',{p_state:next});
      if(error) throw error;
    }
    setData(next);
  },[session]);

  const transactions=useMemo(()=>[...data.transactions].sort((a,b)=>(b.date||'').localeCompare(a.date||'')),[data.transactions]);
  const month= today().slice(0,7);
  const monthTx=data.transactions.filter(t=>t.date?.slice(0,7)===month);
  const income=monthTx.filter(t=>t.type==='income').reduce((n,t)=>n+t.amount,0);
  const expense=monthTx.filter(t=>t.type==='expense').reduce((n,t)=>n+t.amount,0);
  const balance=data.accounts.reduce((n,a)=>n+(Number(a.balance)||0),0);
  const visibleTx=transactions.filter(t=>(t.title+' '+t.category).toLowerCase().includes(search.toLowerCase()));

  const submitAuth=async()=>{
    if(!supabase){Alert.alert('Подключение не настроено','Нужны адрес Supabase и публичный anon key в mobile/.env.');return;}
    if(!email.trim()||password.length<6){Alert.alert('Проверь данные','Введи email и пароль минимум из 6 символов.');return;}
    setBusy(true);
    const result=signUp?await supabase.auth.signUp({email:email.trim(),password}):await supabase.auth.signInWithPassword({email:email.trim(),password});
    setBusy(false);
    if(result.error){Alert.alert('Ошибка входа',result.error.message);return;}
    if(signUp&&!result.data.session){Alert.alert('Подтверди почту','Проверь почту, подтверди регистрацию и войди.');return;}
    setSession(result.data.session);
    if(result.data.session){try{await refresh(result.data.session);}catch(e:any){Alert.alert('Ошибка загрузки',e.message||'');}}
  };

  const addTransaction=async()=>{
    const value=Number(amount.replace(',','.'));
    if(!Number.isFinite(value)||value<=0){Alert.alert('Проверь сумму','Сумма должна быть больше нуля.');return;}
    const account=data.accounts[0];
    if(!account){Alert.alert('Нет счёта','Добавь счёт в веб-версии FinFlow.');return;}
    const tx:Tx={id:uid(),title:title.trim()||category,amount:value,type:txType,category,accountId:account.id,date:txDate,createdBy:session?.user.id||null,createdByName:data.profile.name||'Участник'};
    const next={...data,accounts:data.accounts.map(a=>a.id===account.id?{...a,balance:(Number(a.balance)||0)+(txType==='income'?value:-value)}:a),transactions:[tx,...data.transactions]};
    setSaving(true);
    try{await persist(next);setModal(false);setAmount('');setTitle('');setTxDate(today());setPage('home');}
    catch(e:any){Alert.alert('Не сохранилось',e.message||'Проверь подключение.');}
    finally{setSaving(false);}
  };

  const logout=async()=>{if(supabase)await supabase.auth.signOut();setSession(null);setData(fresh());setPage('home');};

  if(booting) return <SafeAreaView style={styles.center}><StatusBar barStyle="light-content"/><ActivityIndicator size="large" color={C.purple}/><Text style={styles.muted}>Загружаем FinFlow…</Text></SafeAreaView>;
  if(!session) return <SafeAreaView style={styles.safe}><StatusBar barStyle="light-content"/><KeyboardAvoidingView behavior={Platform.OS==='ios'?'padding':undefined} style={styles.authWrap}><View style={styles.brandMark}><Text style={styles.brandMarkText}>F</Text></View><Text style={styles.brand}>FinFlow</Text><Text style={styles.subtitle}>Твои деньги. Под твоим контролем.</Text><View style={styles.panel}><Text style={styles.panelTitle}>{signUp?'Создать аккаунт':'С возвращением'}</Text><Field label="EMAIL" value={email} onChangeText={setEmail} placeholder="name@example.com" keyboardType="email-address"/><Field label="ПАРОЛЬ" value={password} onChangeText={setPassword} placeholder="Минимум 6 символов"/><PrimaryButton title={busy?'Подключаем…':signUp?'Зарегистрироваться':'Войти в FinFlow'} onPress={submitAuth}/><Pressable onPress={()=>setSignUp(!signUp)}><Text style={styles.switchText}>{signUp?'Уже есть аккаунт? Войти':'Нет аккаунта? Создать'}</Text></Pressable></View></KeyboardAvoidingView></SafeAreaView>;

  const header=<View style={styles.header}><View><Text style={styles.kicker}>ЛИЧНЫЕ ФИНАНСЫ</Text><Text style={styles.heading}>FinFlow</Text></View><View style={styles.avatar}><Text style={styles.avatarText}>{(data.profile.name||'F').slice(0,1).toUpperCase()}</Text></View></View>;
  const txCard=(tx:Tx)=><View key={tx.id} style={styles.txRow}><View style={[styles.txIcon,{backgroundColor:(data.categories.find(c=>c.name===tx.category)?.color||C.purple)+'22'}]}><Text>{data.categories.find(c=>c.name===tx.category)?.icon||(tx.type==='income'?'↙':'↗')}</Text></View><View style={styles.txText}><Text style={styles.txTitle}>{tx.title||tx.category}</Text><Text style={styles.muted}>{tx.category} · {tx.date}</Text></View><Text style={[styles.txAmount,{color:tx.type==='income'?C.green:C.red}]}>{tx.type==='income'?'+':'−'}{money(tx.amount,data.settings.currency)}</Text></View>;

  const home=<><View style={styles.balanceCard}><Text style={styles.muted}>ОБЩИЙ БАЛАНС</Text><Text style={styles.balance}>{data.settings.hideBalances?'••••••':money(balance,data.settings.currency)}</Text><View style={styles.balanceFoot}><Text style={styles.positive}>↗ {money(income,data.settings.currency)} доходы</Text><Text style={styles.negative}>↘ {money(expense,data.settings.currency)} расходы</Text></View></View><View style={styles.statsRow}><Stat label="Доходы за месяц" value={money(income,data.settings.currency)} color={C.green}/><Stat label="Расходы за месяц" value={money(expense,data.settings.currency)} color={C.red}/></View><Text style={styles.section}>Быстрые действия</Text><View style={styles.actions}><Pressable style={styles.action} onPress={()=>{setTxType('expense');setCategory('Продукты');setModal(true);}}><Text style={styles.actionIcon}>＋</Text><Text style={styles.actionLabel}>Расход</Text></Pressable><Pressable style={styles.action} onPress={()=>{setTxType('income');setCategory('Зарплата');setModal(true);}}><Text style={[styles.actionIcon,{color:C.green}]}>↙</Text><Text style={styles.actionLabel}>Доход</Text></Pressable><Pressable style={styles.action} onPress={()=>setPage('debts')}><Text style={styles.actionIcon}>▤</Text><Text style={styles.actionLabel}>Кредиты</Text></Pressable><Pressable style={styles.action} onPress={()=>setPage('family')}><Text style={styles.actionIcon}>♧</Text><Text style={styles.actionLabel}>Семья</Text></Pressable></View><View style={styles.sectionRow}><Text style={styles.section}>Последние операции</Text><Pressable onPress={()=>setPage('transactions')}><Text style={styles.link}>Все операции</Text></Pressable></View><View style={styles.panel}>{transactions.slice(0,6).length?transactions.slice(0,6).map(txCard):<View style={styles.empty}><Text style={styles.emptyIcon}>◷</Text><Text style={styles.emptyTitle}>Пока нет операций</Text><Text style={styles.muted}>Добавь первый доход или расход.</Text></View>}</View><Text style={styles.section}>Мои счета</Text><View style={styles.panel}>{data.accounts.map(a=><View key={a.id} style={styles.accountRow}><View style={[styles.accountDot,{backgroundColor:a.color||C.purple}]}/><Text style={styles.accountName}>{a.name}</Text><Text style={styles.accountBalance}>{money(a.balance,data.settings.currency)}</Text></View>)}</View></>;

  const history=<><TextInput value={search} onChangeText={setSearch} placeholder="Поиск по операциям" placeholderTextColor={C.muted} style={styles.search}/><View style={styles.panel}>{visibleTx.length?visibleTx.map(txCard):<Text style={styles.emptyTitle}>Операций пока нет</Text>}</View></>;
  const analytics=<><View style={styles.statsRow}><Stat label="Доходы" value={money(income,data.settings.currency)} color={C.green}/><Stat label="Расходы" value={money(expense,data.settings.currency)} color={C.red}/></View><View style={styles.panel}><Text style={styles.panelTitle}>Баланс за месяц</Text><Text style={[styles.balance,{fontSize:28,color:income-expense>=0?C.green:C.red}]}>{money(income-expense,data.settings.currency)}</Text><Text style={styles.muted}>Доходы минус расходы</Text></View><Text style={styles.section}>Расходы по категориям</Text><View style={styles.panel}>{data.categories.filter(c=>c.type==='expense').map(c=>{const total=monthTx.filter(t=>t.type==='expense'&&t.category===c.name).reduce((n,t)=>n+t.amount,0);if(!total)return null;return <View key={c.name} style={styles.categoryRow}><Text>{c.icon}  {c.name}</Text><Text style={styles.accountBalance}>{money(total,data.settings.currency)}</Text></View>;})}</View></>;
  const debts=<><View style={styles.balanceCard}><Text style={styles.muted}>ОСТАТОК ПО ДОЛГАМ</Text><Text style={styles.balance}>{money(data.debts.reduce((n,d)=>n+(Number(d.balance)||0),0),data.settings.currency)}</Text><Text style={styles.muted}>{data.debts.length} активных обязательств</Text></View><View style={styles.panel}>{data.debts.length?data.debts.map(d=><View key={d.id} style={styles.debtRow}><View style={{flex:1}}><Text style={styles.txTitle}>{d.name}</Text><Text style={styles.muted}>Ставка {d.rate||0}% · платёж {money(d.payment||0,data.settings.currency)}</Text></View><Text style={styles.txAmount}>{money(d.balance,data.settings.currency)}</Text></View>):<Text style={styles.muted}>Кредитов пока нет. Добавь их в веб-версии FinFlow — они появятся здесь.</Text>}</View></>;
  const family=<><View style={styles.balanceCard}><Text style={styles.muted}>FINFLOW FAMILY</Text><Text style={styles.panelTitle}>{data.family?.name||'Семейный бюджет'}</Text><Text style={styles.muted}>{data.family?'Общий семейный кошелёк':'Семейное пространство ещё не создано'}</Text></View><View style={styles.panel}>{familyMembers.length?familyMembers.map(m=><View key={m.id} style={styles.memberRow}><View style={styles.memberAvatar}><Text style={styles.avatarText}>{(m.name||'У').slice(0,1)}</Text></View><View style={{flex:1}}><Text style={styles.txTitle}>{m.name}</Text><Text style={styles.muted}>{m.role==='owner'?'Создатель':m.role}</Text></View></View>):<Text style={styles.muted}>Создай семью в веб-версии FinFlow или войди по приглашению — участники появятся здесь.</Text>}</View><View style={styles.panel}><Text style={styles.panelTitle}>Операции семьи</Text>{transactions.slice(0,12).map(txCard)}</View></>;
  const more=<View style={styles.panel}><Text style={styles.panelTitle}>Аккаунт</Text><Text style={styles.muted}>{session.user.email}</Text><Text style={styles.section}>Валюта</Text><View style={styles.chips}>{['RUB','EUR','USD','KZT'].map(v=><Pressable key={v} onPress={async()=>{try{await persist({...data,settings:{...data.settings,currency:v}});}catch(e:any){Alert.alert('Не сохранено',e.message);}}} style={[styles.chip,data.settings.currency===v&&styles.chipActive]}><Text style={styles.chipText}>{v}</Text></Pressable>)}</View><PrimaryButton title="Выйти из аккаунта" onPress={logout} light/></View>;
  const pages:any={home,transactions:history,analytics,debts,family,more};
  const titles:any={home:'Главная',transactions:'Операции',analytics:'Аналитика',debts:'Кредиты',family:'Семья',more:'Ещё'};
  return <SafeAreaView style={styles.safe}><StatusBar barStyle="light-content"/><View style={styles.appHeader}>{header}</View><ScrollView style={styles.scroll} contentContainerStyle={styles.content}><Text style={styles.pageTitle}>{titles[page]}</Text>{pages[page]}</ScrollView><View style={styles.tabBar}>{[['home','⌂','Главная'],['transactions','⇄','Операции'],['analytics','▥','Аналитика'],['family','♧','Семья'],['more','☰','Ещё']].map(([key,icon,label])=><Pressable key={key} style={styles.tab} onPress={()=>setPage(key)}><Text style={[styles.tabIcon,{color:page===key?C.purple:C.muted}]}>{icon}</Text><Text style={[styles.tabLabel,{color:page===key?C.purple:C.muted}]}>{label}</Text></Pressable>)}</View>
    <Modal visible={modal} animationType="slide" transparent onRequestClose={()=>setModal(false)}><KeyboardAvoidingView behavior={Platform.OS==='ios'?'padding':undefined} style={styles.modalShade}><View style={styles.modalCard}><View style={styles.modalTop}><Text style={styles.modalTitle}>Новая операция</Text><Pressable onPress={()=>setModal(false)}><Text style={styles.close}>✕</Text></Pressable></View><View style={styles.typeSwitch}><Pressable onPress={()=>{setTxType('expense');setCategory('Продукты');}} style={[styles.typeButton,txType==='expense'&&styles.typeExpense]}><Text style={styles.typeText}>Расход</Text></Pressable><Pressable onPress={()=>{setTxType('income');setCategory('Зарплата');}} style={[styles.typeButton,txType==='income'&&styles.typeIncome]}><Text style={styles.typeText}>Доход</Text></Pressable></View><Field label="СУММА" value={amount} onChangeText={setAmount} placeholder="0" keyboardType="decimal-pad"/><Field label="НАЗВАНИЕ (НЕОБЯЗАТЕЛЬНО)" value={title} onChangeText={setTitle} placeholder="Например, продукты на неделю"/><Text style={styles.fieldLabel}>КАТЕГОРИЯ</Text><View style={styles.chips}>{data.categories.filter(c=>c.type===txType).map(c=><Pressable key={c.name} onPress={()=>setCategory(c.name)} style={[styles.chip,category===c.name&&styles.chipActive]}><Text style={styles.chipText}>{c.icon} {c.name}</Text></Pressable>)}</View><Field label="ДАТА (ГГГГ-ММ-ДД)" value={txDate} onChangeText={setTxDate} placeholder={today()}/><PrimaryButton title={saving?'Сохраняем…':'Сохранить операцию'} onPress={addTransaction}/></View></KeyboardAvoidingView></Modal>
  </SafeAreaView>;
}

const styles=StyleSheet.create({
 safe:{flex:1,backgroundColor:C.bg},center:{flex:1,backgroundColor:C.bg,alignItems:'center',justifyContent:'center',gap:14},authWrap:{flex:1,justifyContent:'center',padding:24},brandMark:{width:54,height:54,borderRadius:18,backgroundColor:'#26334B',alignItems:'center',justifyContent:'center',alignSelf:'center'},brandMarkText:{fontSize:28,fontWeight:'900',color:C.purple},brand:{fontSize:34,fontWeight:'900',color:C.text,textAlign:'center',marginTop:14},subtitle:{color:C.muted,textAlign:'center',marginTop:6,marginBottom:30},panel:{backgroundColor:C.surface,borderColor:C.border,borderWidth:1,borderRadius:20,padding:17,marginBottom:14},panelTitle:{fontSize:18,fontWeight:'800',color:C.text,marginBottom:12},fieldWrap:{marginBottom:14},fieldLabel:{fontSize:10,letterSpacing:1.4,color:C.muted,fontWeight:'800',marginBottom:8},input:{backgroundColor:'#0E1722',borderColor:C.border,borderWidth:1,borderRadius:13,color:C.text,paddingHorizontal:14,paddingVertical:13,fontSize:15},primaryButton:{backgroundColor:C.purple,padding:15,borderRadius:14,alignItems:'center',marginTop:8},primaryButtonText:{color:'#101522',fontWeight:'900',fontSize:14},lightButton:{backgroundColor:'#26374A',marginTop:20},lightButtonText:{color:C.text},switchText:{color:C.purple,textAlign:'center',marginTop:18,fontWeight:'700'},appHeader:{paddingHorizontal:20,paddingTop:8},header:{flexDirection:'row',justifyContent:'space-between',alignItems:'center',marginBottom:12},kicker:{fontSize:9,letterSpacing:2,color:C.muted,fontWeight:'800'},heading:{fontSize:26,fontWeight:'900',color:C.text,marginTop:3},avatar:{width:40,height:40,borderRadius:14,backgroundColor:'#26334B',alignItems:'center',justifyContent:'center'},avatarText:{color:C.purple,fontWeight:'900',fontSize:16},scroll:{flex:1},content:{paddingHorizontal:18,paddingTop:8,paddingBottom:24},pageTitle:{fontSize:20,fontWeight:'800',color:C.text,marginBottom:16},balanceCard:{backgroundColor:C.surface2,borderColor:'#34465E',borderWidth:1,borderRadius:24,padding:21,marginBottom:13},muted:{color:C.muted,fontSize:12},balance:{fontSize:35,fontWeight:'900',color:C.text,marginTop:9,letterSpacing:-1},balanceFoot:{flexDirection:'row',gap:15,marginTop:16},positive:{color:C.green,fontSize:11,fontWeight:'700'},negative:{color:C.red,fontSize:11,fontWeight:'700'},statsRow:{flexDirection:'row',gap:10,marginBottom:4},stat:{flex:1,backgroundColor:C.surface,borderColor:C.border,borderWidth:1,borderRadius:17,padding:13},statValue:{fontSize:15,fontWeight:'900',marginTop:7},section:{color:C.text,fontSize:16,fontWeight:'900',marginTop:22,marginBottom:12},actions:{flexDirection:'row',gap:8},action:{flex:1,alignItems:'center',backgroundColor:C.surface,borderColor:C.border,borderWidth:1,borderRadius:16,paddingVertical:14},actionIcon:{fontSize:22,color:C.purple,marginBottom:6},actionLabel:{fontSize:10,color:C.text,fontWeight:'700'},sectionRow:{flexDirection:'row',alignItems:'center',justifyContent:'space-between'},link:{color:C.purple,fontSize:12,fontWeight:'800'},empty:{alignItems:'center',padding:20},emptyIcon:{fontSize:28,color:C.muted,marginBottom:8},emptyTitle:{color:C.text,fontWeight:'800',marginBottom:6},txRow:{flexDirection:'row',alignItems:'center',paddingVertical:12,borderBottomWidth:1,borderBottomColor:C.border,gap:10},txIcon:{width:38,height:38,borderRadius:13,alignItems:'center',justifyContent:'center'},txText:{flex:1},txTitle:{color:C.text,fontWeight:'800',fontSize:13},txAmount:{fontSize:12,fontWeight:'900'},accountRow:{flexDirection:'row',alignItems:'center',paddingVertical:12,gap:10},accountDot:{width:9,height:9,borderRadius:5},accountName:{flex:1,color:C.text,fontWeight:'700'},accountBalance:{color:C.text,fontWeight:'800'},search:{backgroundColor:C.surface,borderColor:C.border,borderWidth:1,borderRadius:13,padding:13,color:C.text,marginBottom:12},categoryRow:{flexDirection:'row',justifyContent:'space-between',paddingVertical:12,borderBottomWidth:1,borderBottomColor:C.border},debtRow:{flexDirection:'row',alignItems:'center',paddingVertical:13,borderBottomColor:C.border,borderBottomWidth:1,gap:12},memberRow:{flexDirection:'row',alignItems:'center',paddingVertical:12,gap:12},memberAvatar:{width:38,height:38,borderRadius:13,backgroundColor:'#26334B',alignItems:'center',justifyContent:'center'},chips:{flexDirection:'row',flexWrap:'wrap',gap:8,marginVertical:10},chip:{paddingHorizontal:11,paddingVertical:9,borderRadius:20,borderWidth:1,borderColor:C.border,backgroundColor:'#0E1722'},chipActive:{borderColor:C.purple,backgroundColor:'#28324D'},chipText:{fontSize:11,color:C.text,fontWeight:'700'},tabBar:{flexDirection:'row',justifyContent:'space-around',backgroundColor:C.surface,borderTopWidth:1,borderTopColor:C.border,paddingTop:10,paddingBottom:Platform.OS==='ios'?7:12},tab:{alignItems:'center',gap:3,minWidth:54},tabIcon:{fontSize:18},tabLabel:{fontSize:9,fontWeight:'700'},modalShade:{flex:1,justifyContent:'flex-end',backgroundColor:'#0009'},modalCard:{backgroundColor:C.surface,borderTopLeftRadius:25,borderTopRightRadius:25,padding:20,maxHeight:'92%'},modalTop:{flexDirection:'row',justifyContent:'space-between',alignItems:'center',marginBottom:14},modalTitle:{fontSize:20,fontWeight:'900',color:C.text},close:{fontSize:20,color:C.muted,padding:4},typeSwitch:{flexDirection:'row',gap:8,marginBottom:16},typeButton:{flex:1,padding:12,borderRadius:12,alignItems:'center',backgroundColor:'#0E1722'},typeExpense:{backgroundColor:'#512C3A'},typeIncome:{backgroundColor:'#19463D'},typeText:{color:C.text,fontWeight:'800'}
});

// Native iOS build retry after JSX fix.

// Native iOS build retry on Xcode 27 runner.
