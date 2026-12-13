(function(){
'use strict';
var root=document.querySelector('[data-waei-course]');
if(!root)return;
var stages=[].slice.call(root.querySelectorAll('[data-stage]'));
var thumbs=[].slice.call(root.querySelectorAll('[data-thumb]'));
var dots=[].slice.call(root.querySelectorAll('[data-progress-dot]'));
var step=1,score=0,found=0,soundOn=true;
var answered={};

function tone(kind){
  if(!soundOn||!window.AudioContext)return;
  try{
    var ac=tone.ac||(tone.ac=new AudioContext());
    var o=ac.createOscillator(),g=ac.createGain();
    o.type='sine';o.frequency.value=kind==='good'?660:220;
    g.gain.setValueAtTime(.0001,ac.currentTime);
    g.gain.exponentialRampToValueAtTime(.08,ac.currentTime+.01);
    g.gain.exponentialRampToValueAtTime(.0001,ac.currentTime+.16);
    o.connect(g);g.connect(ac.destination);o.start();o.stop(ac.currentTime+.17);
  }catch(e){}
}
function unlock(n){
  var t=root.querySelector('[data-thumb="'+n+'"]');
  if(t)t.disabled=false;
}
function render(){
  stages.forEach(function(s){
    var on=+s.dataset.stage===step;
    s.hidden=!on;s.classList.toggle('is-active',on);
  });
  thumbs.forEach(function(t){
    var n=+t.dataset.thumb;
    t.classList.toggle('is-active',n===step);
    t.classList.toggle('is-done',n<step&&!t.disabled);
  });
  dots.forEach(function(d){
    var n=+d.dataset.progressDot;
    d.classList.toggle('is-active',n===step);
    d.classList.toggle('is-done',n<step);
  });
  var num=root.querySelector('[data-step-number]');
  if(num)num.textContent=step;
  var sc=root.querySelector('[data-training-score]');
  if(sc)sc.textContent=score+'/4';
  window.scrollTo({top:0,behavior:'smooth'});
}
function go(n){
  step=Math.max(1,Math.min(5,n));
  unlock(step);
  render();
}
function setFeedback(stage,good,goodText,badText){
  var box=stage.querySelector('[data-feedback]');
  if(!box)return;
  box.hidden=false;
  box.className='wc-feedback '+(good?'good':'bad')+(box.classList.contains('wc-feedback-center')?' wc-feedback-center':'');
  box.innerHTML=(good?'<i class="bi bi-check-circle-fill"></i> ':'<i class="bi bi-exclamation-triangle-fill"></i> ')+(good?goodText:badText);
}

root.querySelectorAll('[data-choice-group]').forEach(function(group){
  group.addEventListener('click',function(e){
    var b=e.target.closest('[data-answer]');
    if(!b||answered[group.dataset.choiceGroup])return;
    var good=b.dataset.answer==='correct';
    answered[group.dataset.choiceGroup]=true;
    group.querySelectorAll('[data-answer]').forEach(function(x){x.disabled=true;});
    b.classList.add(good?'is-correct':'is-wrong');
    if(good){score++;tone('good');}else tone('bad');
    var st=group.closest('[data-stage]');
    if(group.dataset.choiceGroup==='scene'){
      setFeedback(st,good,'ممتاز. التحقق من الرسالة والرابط قبل أي تفاعل هو أفضل بداية.','التصرف الآمن يبدأ بالتوقف والتحقق قبل الضغط أو الرد.');
    }else if(group.dataset.choiceGroup==='decision'){
      setFeedback(st,good,'صحيح. لا تتفاعل مع الرسالة، وبلّغ عبر القناة المعتمدة حتى يمكن حماية بقية المستخدمين.','الحذف أو إعادة التوجيه لا يساعد الجهة على التعامل مع حملة التصيد.');
    }else{
      setFeedback(st,good,'صحيح. هذا هو نطاق الجهة الحقيقي؛ لاحظ أين ينتهي اسم النطاق.','وجود اسم الجهة داخل الرابط لا يعني أنه تابع لها. ركّز على نهاية النطاق الحقيقي.');
    }
    var next=st.querySelector('[data-next]');
    if(next)next.disabled=false;
  });
});

root.querySelectorAll('[data-hotspot]').forEach(function(h){
  h.addEventListener('click',function(){
    if(h.classList.contains('is-found'))return;
    h.classList.add('is-found');h.disabled=true;found++;tone('good');
    var c=root.querySelector('[data-found-count]');if(c)c.textContent=found;
    var coach=root.querySelector('[data-coach]');
    if(coach){
      coach.innerHTML='<div class="wc-coach-icon"><i class="bi bi-check2"></i></div><span>'+h.dataset.title+'</span><h3>أحسنت، هذا مؤشر مهم</h3><p>'+h.dataset.text+'</p><div class="wc-found"><strong>'+found+'</strong><span>/ 3 مؤشرات</span></div>';
    }
    if(found>=3){
      if(!answered.hotspots){answered.hotspots=true;score++;}
      var st=h.closest('[data-stage]'),next=st.querySelector('[data-next]');
      if(next)next.disabled=false;
      unlock(3);
    }
  });
});

root.querySelectorAll('[data-next]').forEach(function(b){
  b.addEventListener('click',function(){
    if(b.disabled)return;
    unlock(step+1);go(step+1);
  });
});
root.querySelectorAll('[data-prev]').forEach(function(b){b.addEventListener('click',function(){go(step-1);});});
thumbs.forEach(function(t){
  t.addEventListener('click',function(){
    if(!t.disabled)go(+t.dataset.thumb);
  });
});
var restart=root.querySelector('[data-restart]');
if(restart)restart.addEventListener('click',function(){window.location.reload();});

var sound=root.querySelector('[data-course-sound]');
if(sound)sound.addEventListener('click',function(){
  soundOn=!soundOn;
  sound.innerHTML='<i class="bi '+(soundOn?'bi-volume-up':'bi-volume-mute')+'"></i>';
  sound.title=soundOn?'إيقاف الصوت':'تشغيل الصوت';
  if(soundOn)tone('good');
});

render();
})();