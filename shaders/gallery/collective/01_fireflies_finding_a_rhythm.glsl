#version 300 es
// 906 · Fireflies finding a rhythm
// uOpen fades out spatial phase locking. Time wraps after three seconds.
// Hash adapted from Dave Hoskins. ACES fit by Krzysztof Narkowicz.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float TAU=6.2831853;
float t,aa,lockPhase,energy;
vec3 glow=vec3(1.,.84,.082);
float sq(float x){return x*x;}
float norm2(vec2 p){return dot(p,p);}
float hash(vec2 p){
 vec3 a=fract(p.xyx*vec3(.1031,.11369,.13787));
 a+=dot(a,a.yzx+19.19); return fract((a.x+a.y)*a.z);
}
float noise(vec2 p){
 vec2 a=floor(p),b=fract(p);b=b*b*(3.-2.*b);
 return mix(mix(hash(a),hash(a+vec2(1,0)),b.x),mix(hash(a+vec2(0,1)),hash(a+1.),b.x),b.y);
}
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float mask(float d,float w){return 1.-smoothstep(-w,w,d);}
float seg(vec2 p,vec2 a,vec2 b){
 vec2 v=b-a;return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.,1.));
}
float pulse(float phase,float group){
 float x=6.*t-2.4*TAU+mix(phase,group,lockPhase);
 return .025+.975*exp2(3.5*(cos(x)-1.));
}
vec3 woods(vec2 p){
 vec2 q=p+vec2(.14,-.13);
 float mist=exp2(-4.*norm2(q*vec2(.87,1.6)));
 float f=noise(p*5.)+.55*noise(p*12.)+.26*noise(p*25.)+.15*noise(p*55.);
 vec3 sky=uLightMode==3?vec3(.29,.24,.22):vec3(.093,.245,.32);
 vec3 c=sky*mist*.64*(.36+.8*f);
 for(int i=0;i<4;i++){
  float k=float(i);
  vec2 h=p+vec2(k*3.41,0);
  float x=h.x*(12.-2.6*k)+.41*sin(h.x*8.)*p.y+.12*noise(h*3.);
  float r=hash(vec2(floor(x),k));
  float trunk=mask(abs(fract(x)-.25-.5*r)-.028-.115*r,.09);
  float leaves=smoothstep(.87,1.28,f+.105*noise(h*71.)+.64*p.y-.24*mist+.22*noise(h*18.));
  c=mix(c,sky*(.23-.07*k)*mist,max(trunk,leaves)*(.54+.12*k));
 }
 float wind=.009*sin(t+p.y*2.);
 vec2 air=p+vec2(wind,.003*cos(t));
 float mottle=noise(air*vec2(17.,9.))+.47*noise(air*vec2(39.,31.))+.19*noise(air*77.);
 c*=smoothstep(-.39,.07,p.y+.19*f);
 c*=.58+.44*mottle;
 c+=sky*.063*mist*mottle*smoothstep(.21,.75,noise(air*vec2(7.,17.)));
 return c+vec3(.002,.009,.014);
}
// Fixed initial conditions baked from hash(id, seed). No texture fetches.
const vec4 flock[106]=vec4[](
 vec4(0.00903320,0.68383789,0.03125000,0.59863281),
 vec4(0.04003906,0.05535889,0.85009766,0.46875000),
 vec4(0.05456543,0.57720947,0.65551758,0.20007324),
 vec4(0.06591797,0.27551270,0.08251953,0.80566406),
 vec4(0.06933594,0.71423340,0.51220703,0.38769531),
 vec4(0.07470703,0.29589844,0.47241211,0.37207031),
 vec4(0.08154297,0.66259766,0.69921875,0.36767578),
 vec4(0.08215332,0.63076782,0.33081055,0.93701172),
 vec4(0.09338379,0.42115021,0.14257812,0.40966797),
 vec4(0.09960938,0.80456543,0.55676270,0.60314941),
 vec4(0.11596680,0.04187012,0.31347656,0.87939453),
 vec4(0.11694336,0.04248047,0.03271484,0.20458984),
 vec4(0.14868164,0.55761719,0.00463867,0.57421875),
 vec4(0.17431641,0.78039551,0.37817383,0.65356445),
 vec4(0.18847656,0.43872070,0.46337891,0.95190430),
 vec4(0.18896484,0.47973633,0.97607422,0.72851562),
 vec4(0.19372559,0.51777649,0.56103516,0.08898926),
 vec4(0.19410706,0.40709743,0.44964600,0.80401611),
 vec4(0.19842529,0.02694702,0.90295410,0.70727539),
 vec4(0.19848633,0.88110352,0.80444336,0.00634766),
 vec4(0.20068359,0.01080322,0.05273438,0.20605469),
 vec4(0.20718384,0.33361435,0.76275635,0.85650635),
 vec4(0.21972656,0.89700317,0.76489258,0.06250000),
 vec4(0.22216797,0.16540527,0.57861328,0.02539062),
 vec4(0.22430420,0.89772034,0.70385742,0.05883789),
 vec4(0.23974609,0.82489014,0.15258789,0.03259277),
 vec4(0.26391602,0.27429199,0.77319336,0.48217773),
 vec4(0.26586914,0.01669312,0.09448242,0.33862305),
 vec4(0.29785156,0.60845947,0.85498047,0.25219727),
 vec4(0.30541992,0.35931396,0.80249023,0.65258789),
 vec4(0.31494141,0.93292236,0.67431641,0.13354492),
 vec4(0.32177734,0.10479736,0.68359375,0.60595703),
 vec4(0.32189941,0.71923828,0.20581055,0.79589844),
 vec4(0.34234619,0.44232941,0.21398926,0.12817383),
 vec4(0.34887695,0.91006470,0.25439453,0.92102051),
 vec4(0.35083008,0.18481445,0.64013672,0.84887695),
 vec4(0.35400391,0.95312500,0.79833984,0.49707031),
 vec4(0.36108398,0.88317108,0.95959473,0.76684570),
 vec4(0.36230469,0.49645996,0.77832031,0.47167969),
 vec4(0.37573242,0.83984375,0.74609375,0.62207031),
 vec4(0.39282227,0.42944336,0.71411133,0.07568359),
 vec4(0.39843750,0.83728027,0.49804688,0.89599609),
 vec4(0.42407227,0.83087158,0.00781250,0.72705078),
 vec4(0.43225098,0.97338867,0.80224609,0.05078125),
 vec4(0.44702148,0.89758301,0.44824219,0.35546875),
 vec4(0.46215820,0.24755859,0.26953125,0.19580078),
 vec4(0.46557617,0.62878418,0.84863281,0.41015625),
 vec4(0.47778320,0.23522949,0.65380859,0.05175781),
 vec4(0.48876953,0.13989258,0.21826172,0.69238281),
 vec4(0.49462891,0.31542969,0.18701172,0.70605469),
 vec4(0.50732422,0.42431641,0.48779297,0.02832031),
 vec4(0.53247070,0.59661865,0.51733398,0.21728516),
 vec4(0.53796387,0.70239258,0.78735352,0.43627930),
 vec4(0.54541016,0.67456055,0.48974609,0.31347656),
 vec4(0.54846191,0.35955811,0.67016602,0.86010742),
 vec4(0.54907227,0.00524902,0.20068359,0.13232422),
 vec4(0.55029297,0.53759766,0.51904297,0.35205078),
 vec4(0.55328369,0.21797180,0.70715332,0.72753906),
 vec4(0.55334473,0.85491943,0.03027344,0.35424805),
 vec4(0.58422852,0.78466797,0.36230469,0.89038086),
 vec4(0.59033203,0.59623718,0.50866699,0.95104980),
 vec4(0.59552002,0.69253540,0.78808594,0.12988281),
 vec4(0.59570312,0.02697754,0.95605469,0.83740234),
 vec4(0.60717773,0.49462891,0.20507812,0.39648438),
 vec4(0.61108398,0.45727539,0.77832031,0.23730469),
 vec4(0.62829590,0.99621582,0.10083008,0.39721680),
 vec4(0.63305664,0.97688293,0.32409668,0.74572754),
 vec4(0.64013672,0.71282959,0.97900391,0.30957031),
 vec4(0.66381836,0.79174805,0.86035156,0.15527344),
 vec4(0.66748047,0.79248047,0.99121094,0.44970703),
 vec4(0.68066406,0.88049316,0.60937500,0.37353516),
 vec4(0.68542480,0.65655518,0.13891602,0.56787109),
 vec4(0.68847656,0.92175293,0.24804688,0.03808594),
 vec4(0.69726562,0.09008789,0.22900391,0.81298828),
 vec4(0.71063232,0.23599243,0.95593262,0.67541504),
 vec4(0.71459961,0.99450684,0.12695312,0.02001953),
 vec4(0.74450684,0.25268555,0.04101562,0.03320312),
 vec4(0.74877930,0.35644531,0.98754883,0.43041992),
 vec4(0.76525879,0.71459961,0.49584961,0.24536133),
 vec4(0.77722168,0.02929688,0.29980469,0.89770508),
 vec4(0.78622437,0.13867188,0.83935547,0.15325928),
 vec4(0.79016113,0.28964233,0.71984863,0.69042969),
 vec4(0.79052734,0.62771606,0.49365234,0.75500488),
 vec4(0.79882812,0.35241699,0.81835938,0.27636719),
 vec4(0.84680176,0.44891357,0.08178711,0.90417480),
 vec4(0.85595703,0.41555786,0.42736816,0.15344238),
 vec4(0.87109375,0.91784668,0.77502441,0.58959961),
 vec4(0.87316895,0.42645264,0.47241211,0.40979004),
 vec4(0.87646484,0.82641602,0.12060547,0.27050781),
 vec4(0.88119507,0.62734222,0.68103027,0.88513184),
 vec4(0.88305664,0.27444458,0.53613281,0.50561523),
 vec4(0.89697266,0.65991211,0.11083984,0.47583008),
 vec4(0.89965820,0.34741211,0.21191406,0.16552734),
 vec4(0.90014648,0.28674316,0.04321289,0.33813477),
 vec4(0.90600586,0.47827148,0.52539062,0.97802734),
 vec4(0.90844727,0.95153809,0.73242188,0.39501953),
 vec4(0.91284180,0.43322754,0.15966797,0.39257812),
 vec4(0.92114258,0.48742676,0.79638672,0.33056641),
 vec4(0.92330933,0.86801529,0.23986816,0.66156006),
 vec4(0.92364502,0.04025269,0.09826660,0.98559570),
 vec4(0.92529297,0.07641602,0.23339844,0.96972656),
 vec4(0.92626953,0.99584961,0.14697266,0.40209961),
 vec4(0.94067383,0.20568848,0.42382812,0.87451172),
 vec4(0.96630859,0.99584961,0.09179688,0.62158203),
 vec4(0.96972656,0.74951172,0.49658203,0.26855469),
 vec4(0.99987793,0.61914062,0.74536133,0.38989258));
const vec4 reeds[62]=vec4[](
 vec4(0.35251617,0.45457077,0.63958740,0.03680420),
 vec4(0.62312317,0.82341003,0.41638184,0.47747803),
 vec4(0.47061157,0.74197388,0.75183105,0.63073730),
 vec4(0.54046631,0.85540771,0.32617188,0.19177246),
 vec4(0.48693848,0.81799316,0.82958984,0.86621094),
 vec4(0.97521973,0.29504395,0.96191406,0.36840820),
 vec4(0.67944336,0.95996094,0.43359375,0.42333984),
 vec4(0.28369141,0.49658203,0.96289062,0.76611328),
 vec4(0.53002930,0.05590820,0.90942383,0.25366211),
 vec4(0.30981445,0.82580566,0.99829102,0.56542969),
 vec4(0.77078247,0.32196045,0.09277344,0.13317871),
 vec4(0.87231445,0.47619629,0.02087402,0.32324219),
 vec4(0.15917969,0.78857422,0.17199707,0.91479492),
 vec4(0.29150391,0.91870117,0.24169922,0.61718750),
 vec4(0.93774414,0.53515625,0.93286133,0.14843750),
 vec4(0.97735596,0.75012207,0.88476562,0.51757812),
 vec4(0.60131836,0.40130615,0.08056641,0.02490234),
 vec4(0.38964844,0.18835449,0.52099609,0.97167969),
 vec4(0.01403809,0.78454590,0.91235352,0.08129883),
 vec4(0.15942383,0.87329102,0.97460938,0.08691406),
 vec4(0.35302734,0.28558350,0.14965820,0.22167969),
 vec4(0.58422852,0.52404785,0.59887695,0.56176758),
 vec4(0.23518372,0.21452332,0.09564209,0.23229980),
 vec4(0.17575073,0.21850586,0.92395020,0.48278809),
 vec4(0.93469238,0.01336670,0.59985352,0.75537109),
 vec4(0.17150879,0.25878906,0.81982422,0.76123047),
 vec4(0.55468750,0.62243652,0.28515625,0.21777344),
 vec4(0.76220703,0.78247070,0.71093750,0.85351562),
 vec4(0.48242188,0.42700195,0.81982422,0.40673828),
 vec4(0.41259766,0.25341797,0.34570312,0.62744141),
 vec4(0.57614136,0.82124329,0.03924561,0.43713379),
 vec4(0.78591919,0.10348511,0.48535156,0.59228516),
 vec4(0.12945557,0.49212646,0.07995605,0.06433105),
 vec4(0.26159668,0.64172363,0.51318359,0.55786133),
 vec4(0.84729004,0.21728516,0.48681641,0.78955078),
 vec4(0.55761719,0.88964844,0.70410156,0.47900391),
 vec4(0.07812500,0.34326172,0.88769531,0.36376953),
 vec4(0.58666992,0.16076660,0.04296875,0.46752930),
 vec4(0.53308105,0.09851074,0.04272461,0.57910156),
 vec4(0.41665649,0.01385498,0.19146729,0.47521973),
 vec4(0.80041504,0.45190430,0.14843750,0.58483887),
 vec4(0.28015137,0.95855713,0.23693848,0.00341797),
 vec4(0.51696777,0.19445801,0.15356445,0.44140625),
 vec4(0.17968750,0.82861328,0.60229492,0.61816406),
 vec4(0.98309326,0.80242920,0.25317383,0.08959961),
 vec4(0.86987305,0.71734619,0.45812988,0.49609375),
 vec4(0.83203125,0.68041992,0.81640625,0.25073242),
 vec4(0.54248047,0.36376953,0.03613281,0.07690430),
 vec4(0.68237305,0.44824219,0.83349609,0.70605469),
 vec4(0.86444092,0.84558105,0.64074707,0.75244141),
 vec4(0.20898438,0.19860840,0.94628906,0.83715820),
 vec4(0.13046265,0.15473938,0.63848877,0.10229492),
 vec4(0.42922974,0.51824951,0.57324219,0.35046387),
 vec4(0.45782471,0.58435059,0.26525879,0.52929688),
 vec4(0.87634277,0.01257324,0.41040039,0.35009766),
 vec4(0.35180664,0.47021484,0.71166992,0.53076172),
 vec4(0.56201172,0.63403320,0.87963867,0.79736328),
 vec4(0.19482422,0.19262695,0.64062500,0.88964844),
 vec4(0.94799805,0.84399414,0.72656250,0.55664062),
 vec4(0.75305176,0.04296875,0.89709473,0.63702393),
 vec4(0.32763672,0.69134521,0.45581055,0.79577637),
 vec4(0.94903564,0.35906982,0.07507324,0.18261719));
const int flightID[106]=int[](76,54,98,77,75,46,29,69,97,15,47,43,105,38,4,58,10,0,60,66,95,88,24,63,68,61,50,53,91,104,33,17,83,51,40,101,79,80,48,65,49,12,21,37,35,94,18,20,28,100,13,45,74,36,82,64,87,22,78,71,39,52,6,72,55,99,23,70,9,26,56,62,85,86,89,73,3,92,16,103,30,44,81,84,90,11,102,32,14,59,2,41,93,8,5,19,96,42,1,31,27,67,34,57,7,25);
// Sorted launch positions. 0.28 halo support + 0.057 maximum drift.
vec3 swarm(vec3 c,vec2 p){
 int lo=0,hi=106;
 for(int k=0;k<7;k++){
  int mid=(lo+hi)/2;
  if(flock[mid].x*1.48-.74<p.x-.338)lo=mid+1;
  else hi=mid;
 }
 for(int i=lo;i<106;i++){
  if(flock[i].x*1.48-.74>p.x+.338)break;
  float j=float(flightID[i]);
  vec2 r=flock[i].xy;
  float z=flock[i].z;
  vec2 pos=(r-.5)*vec2(1.48,.66)+vec2(0,-.076+.077*sin(8.*r.x));
  float a=flock[i].w*TAU;
  pos+=(.013+.031*z)*vec2(cos(t+a)+.28*sin(2.*t+j),.65*sin(t+j)+.25*sin(3.*t+a));
  vec2 v=p-pos;
  float d=norm2(v);
  if(d>.078)continue;
  float g=1.26*sin(pos.x*6.-pos.y*3.-.65);
  float b=pulse(a-3.,g)*energy*smoothstep(.064,.22,length(pos-vec2(.172,.108)));
  float rad=.002+.016*abs(z-.7)+.028*smoothstep(.91,1.,z);
  // The sharper lights carry a thorax and a pair of beating wings.
  if(d<.0037 && z>.32 && z<.92){
   float size=.012+.025*z;
   float heading=-sin(t+a);
   vec2 insectUV=v/size;
   insectUV.x*=heading<0.?-1.:1.;
   insectUV.y-=.07*cos(t+j);
   vec2 body=rot(-.59-.31*sin(t+j))*insectUV;
   body.x/=max(.22,abs(heading));
   float softness=(rad+aa)/size;
   float dd=length((body-vec2(.49,0))*vec2(.38,1.))-.179;
   vec2 wing=rot(-1.71-.54*sin(19.*t+j))*(body-vec2(.61,.08));
   dd=min(dd,length((wing-vec2(.38,0))*vec2(.33,1.))-.13);
   dd=min(dd,length(body-vec2(.85,.024))-.147);
   dd=min(dd,seg(body,vec2(.59,-.023),vec2(.24,-.34))-.047);
   c=mix(c,vec3(.004,.006,.006),mask(dd,softness)*.285*smoothstep(.03,.34,abs(heading))/(.25+softness));
  }
  float disc=mask(sqrt(d)-rad,.001+rad*.18);
  c+=mix(vec3(.58,1.,.16),vec3(1.,.59,.04),r.x*.5+z*.5)*b*
    (disc*.000047/(rad*rad)+.165*exp2(-d*1730.)+.016*exp2(-d*190.));
 }
 return c;
}
vec3 grass(vec3 c,vec2 p,vec2 lamp,float flash){
 if(p.y>.38)return c;
 for(int i=0;i<62;i++){
  float s=reeds[i].x,r=reeds[i].y;
  float x=reeds[i].z*1.8-.9;
  float h=.09+.36*s+.32*abs(x);
  float y=(p.y+.55)/h;
  float blur=i<38?.009:i<56?.001:.023;
  float bend=(r-.5)*.52+.016*sin(t+4.*x);
  float dx=p.x-x-y*y*bend;
  float w=(.004+.016*r)*(1.-y*y);
  if(abs(dx)>w+blur+aa+.026)continue;
  float m=mask(abs(dx)-w,blur+aa)*mask(y-1.,blur*3.);
  vec3 col=vec3(.004,.024,.023)*(.28+s*.72)+vec3(.02,.055,.052)*smoothstep(-.5,1.,dx/max(.001,w))*s;
  col+=flash*glow*.105/(1.+68.*norm2(p-lamp));
  if(i>=38 && i<56){
   float u=dx/max(w,.0002);
   float fibre=mix(.5,noise(vec2(u*5.,y*13.)),smoothstep(aa,6.*aa,w));
   col*=.61+.55*fibre;
   col+=vec3(.06,.15,.17)*(.26+.74*fibre)*exp2(-36.*sq(u+.7))*smoothstep(aa,4.*aa,w)*smoothstep(.34,.96,y);
   float dy=y-(.59+.38*reeds[i].w);
   float height=y-dy;
   vec2 drop=vec2(p.x-x-height*height*bend+.89*(.004+.016*r)*(1.-height*height),h*dy);
   float R=.0026+.004*r;
   float d=length(drop);
   if(d<2.*R){
    vec2 n=drop/R;
    vec3 bead=vec3(.004,.018,.022)+vec3(.08,.17,.19)*smoothstep(.46,1.,d/R)
     +vec3(.44,.84,1.)*exp2(-16.*norm2(n-vec2(-.31,.52)))
     +mix(vec3(.06,.24,.28),glow,flash*.6)*exp2(-8.*norm2(n-vec2(.16,-.56)));
    c=mix(mix(c,col,m),bead,mask(d-R,aa));
    continue;
   }
  }
  c=mix(c,col,m);
 }
 return c;
}

// Local x points forward. Positive y is ventral.
float oval(vec2 q,vec2 size){return (length(q/size)-1.)*min(size.x,size.y);}
vec3 legPair(vec3 c,vec2 p,float w,float side,vec3 rim,vec3 fire){
 for(int i=0;i<3;i++){
  float j=float(i);
  float lag=sin(2.*t-.47*j+side);
  vec2 hip=vec2(.444+.139*j,.062+.019*side);
  vec2 knee=hip+rot(.14*lag+.07*side)*vec2(-.225+.192*j+.024*side,.132+.052*side-.017*j);
  vec2 ankle=knee+rot(.26*sin(t+j+.93*side))*vec2(-.215+.066*j+.109*side,.149-.051*j+.013*side);
  vec2 toe=ankle+rot(.22*lag)*vec2(-.12+.111*j,-.022+.064*side+.039*j);
  vec2 hook=toe+vec2(.024,.025-.013*j);
  float femur=seg(p,hip,knee);
  float tibia=seg(p,knee,ankle);
  float foot=seg(p,ankle,toe);
  float d=min(min(femur-.016,tibia-.009),min(foot-.006,seg(p,toe,hook)-.004));
  d=min(d,min(length(p-hip)-.036,length(p-knee)-.019));
  vec3 bone=vec3(.004,.004,.003)+rim*(.011+.076*exp2(-57000.*sq(femur-.008))*smoothstep(.0,.09,p.x-knee.x)*smoothstep(.018,.061,length(p-hip)))+fire*.068*exp2(-6.*norm2(p));
  c=mix(c,bone*(.55+.45*side),mask(d,w*(1.42-.42*side)));
 }
 return c;
}
// Raised forewings, punctate ridges and narrow translucent margins.
vec3 elytron(vec3 c,vec2 p,float side,float w,vec3 rim,vec3 fire){
 vec2 hinge=vec2(.645,-.105-.021*side);
 vec2 q=rot(2.018+.742*side+.039*sin(17.*t+.43*side)+.058*sin(t))*(p-hinge);
 float u=q.x/(.703+.164*side);
 float v=(q.y+.046*sin(3.36*u)-.021*u)/(.065+.028*side);
 float h=sq(sq(2.*u-1.))+sq(v*(1.21-.24*u));
 if(h>1.7)return c;
 float pores=.19+.62*noise(q*vec2(91.,154.));
 float cord=sin(v*18.+2.*sin(u*4.)+.49*pores);
 float sheen=exp2(-9.*sq(v-.38+.16*sin(6.*u)+.055*cord));
 float lip=smoothstep(.76,.94,h);
 vec3 cover=vec3(.01,.008,.006)*(.56+pores)+rim*(.025+.15*sheen+.067*cord*sheen+.22*exp2(-80.*sq(v-.67)));
 cover+=vec3(.28,.164,.048)*lip*(.28+.72*smoothstep(-.5,.64,v));
 cover*=.47+.86*pores;
 cover+=fire*.038*u*u*mask(v,.27);
 return mix(c,cover*(.54+.46*side),mask(h-1.,w*28.));
}
vec3 flightWing(vec3 c,vec2 p,float side,float w,vec3 rim,vec3 fire){
 float beat=17.*t+.22*side;
 float sweep=sin(beat);
 vec2 q=rot(1.81+.81*side+.49*sweep+.09*sin(t))*(p-vec2(.535,-.094));
 float u=q.x/(1.18-.23*side-.12*cos(beat));
 float bend=.11*sin(3.5*u)*cos(beat-.75*u);
 float v=(q.y+bend)/(.178-.058*cos(beat));
 float span=sqrt(max(.00001,1.-sq(2.*u-1.)))*(.61+.67*u);
 float d=max(abs(v-.22*sin(4.*u)) - span,max(-u,u-1.)*6.);
 if(d>.35)return c;
 vec2 a=vec2(u,v*.175);
 vec2 joint=vec2(.615,.104);
 float vein=min(seg(a,vec2(0),joint),seg(a,joint,vec2(.918,.057)));
 vein=min(vein,seg(a,vec2(.08,.017),vec2(.94,-.011)));
 vein=min(vein,seg(a,vec2(.18,.025),vec2(.81,-.14)));
 vein=min(vein,seg(a,vec2(.21,-.013),vec2(.52,-.105)));
 vein=min(vein,seg(a,vec2(.534,.015),vec2(.89,-.114)));
 vein=min(vein,seg(a,vec2(.43,-.044),joint));
 float fold=sin(v*18.+u*3.+sin(u*11.))*sin(u*3.14);
 float film=.14+.58*exp2(-14.*sq(v-.11+.34*cos(5.*u)+.09*fold));
 vec3 spec=rim*(.071+.51*film+.03*fold)+fire*.027;
 spec+=vec3(.049,.022,.014)*sin(11.*u+4.*v+fold+cos(beat));
 float rib=mask(vein-.003,w*1.27)*.73;
 float edge=mask(abs(d)-.035,w*8.);
 spec=mix(max(spec,vec3(.004)),vec3(.016,.013,.007),rib*.83);
 spec+=rim*edge*.28;
 return mix(c,spec,mask(d,w*12.)*(.19+.33*film+.39*rib+.08*edge));
}
vec3 insect(vec3 c,vec2 p,float b,float w){
 vec3 dark=vec3(.003,.003,.004);
 vec3 rim=uLightMode==2?vec3(.8,.31,.11):uLightMode==3?vec3(.58,.47,.38):vec3(.18,.36,.52);
 vec3 fire=glow*b;
 c+=fire*(.47*exp2(-norm2(p-vec2(0,.108))*6.)+.067*exp2(-norm2(p)*.86));
 if(norm2(p)>3.25)return c;
 c=legPair(c,p,w,0.,rim,fire);
 c=elytron(c,p,0.,w,rim,fire);
 for(int i=0;i<2;i++)c=flightWing(c,p,float(i),w,rim,fire);
 if(p.x<-.49||p.x>1.62||p.y<-.42||p.y>.83)return elytron(c,p,1.,w,rim,fire)+fire*(.32*exp2(-31.*norm2(p-vec2(.014,.138)))+.026*exp2(-4.*norm2(p)));
 float x=p.x,y=p.y;
 float grain=.27+.46*noise(p*124.);
 float fleck=noise(p*51.);
 // A curved stack with paired ventral light plates VI and VII, dark terminal cap.
 float flex=.085+.052*sin(2.*t-.73);
 float yy=y+.011-flex*sq(1.-x*1.82);
 float ax=x-.026*sq(yy/.131)+.014*yy;
 float band=fract((ax+.109)/.116);
 float barrel=sqrt(max(.0001,1.-sq((x-.218)/.407)));
 float radius=(.124+.016*sin(5.*x))*barrel+.008*band;
 float d=max(abs(yy)-radius,max(-.189-x,x-.625));
 float ventral=smoothstep(-.014,.011,yy+.021*sin(3.14*band));
 float lightPlate=mask(abs(ax-.007)-.116,w)*ventral;
 float nv=yy/max(.023,radius);
 float suture=.46+.54*smoothstep(.01,.17,band);
 vec3 shell=dark+rim*(.044+.321*exp2(-17.*sq(nv+.64))+.122*exp2(-32.*sq(nv-.54))*band);
 shell+=vec3(.086,.044,.013)*smoothstep(.7,1.,band)*smoothstep(.32,.8,nv);
 shell*=suture*(.41+.75*grain+.41*fleck);
 shell+=fire*(.16*exp2(-47.*sq(ax))*smoothstep(-.85,.3,nv));
 vec3 panel=vec3(.27,.245,.104)*(.42+.36*grain)+fire*(1.64+.38*fleck-.71*sq(nv-.49));
 c=mix(c,mix(shell,panel*(.55+.45*suture),lightPlate),mask(d,w));
 // Thorax, recessed head and large lateral compound eye.
 vec2 chest=p-vec2(.57,.0);
 float body=oval(chest,vec2(.226,.148));
 float socket=length((chest+vec2(.065,.02))*vec2(.69,1.));
 vec3 thorax=dark+rim*(.072+.19*grain)*exp2(-79.*sq(socket*6.7-.61))*smoothstep(-.02,.139,-chest.y);
 thorax+=vec3(.022,.011,.004)*(fleck+.39)*smoothstep(.025,.15,chest.y);
 c=mix(c,thorax+fire*.014,mask(body,w));
 for(int i=0;i<2;i++){
  float side=float(i);
  vec2 base=vec2(.913,.086);
  vec2 q=rot(-.354+.62*side+.074*sin(2.*t+side))*(p-base);
  float u=q.x/(.43+.074*side);
  float v=q.y+.057*sin(4.*u)+.045*u*u*sin(t+side);
  float da=max(abs(v)-(.011-.006*u)*(.84+.18*sin(64.*u)),max(-q.x,u-1.));
  c=mix(c,dark+rim*.079*grain,mask(da,w));
 }
 vec2 head=p-vec2(.868,.057);
 c=mix(c,dark+rim*.068*grain,mask(oval(head,vec2(.116,.102)),w));
 vec2 eye=(head-vec2(.028,.036))/vec2(.073,.068);
 vec3 lens=dark+rim*(.037*grain+.14*smoothstep(.78,1.,length(eye))*smoothstep(-.4,.58,eye.x)+.54*exp2(-17.*norm2(eye-vec2(.47,-.38)))+.48*exp2(-145.*norm2(eye-vec2(.54,-.27))));
 c=mix(c,lens,mask(length(eye)-1.,w*14.));
 c=legPair(c,p,w,1.,rim,fire);
 // Rounded hood overhangs head. Dark median marking, translucent amber flange.
 vec2 q=(p-vec2(.818,-.057))/vec2(.196,.121);
 q.x+=.13*q.y;
 float h=max(length(q*vec2(.94,1.)),max(-q.x-.767,q.y-.57+.24*q.x));
 float marking=smoothstep(.28,.61,length((q+vec2(.39,.69))*vec2(.68,.87)));
 vec3 shield=mix(vec3(.008,.006,.004),vec3(.58,.068,.008)*(.36-.29*q.y),marking);
 shield=mix(shield,vec3(.25,.123,.051),smoothstep(.83,1.,h));
 shield*=max(.11,.67-.39*q.y)*(.49+.76*grain+.23*fleck);
 shield+=rim*(.47*exp2(-45.*norm2(q-vec2(.59,-.46)))+.32*exp2(-151.*sq(h-.91))*smoothstep(.02,.94,-q.y));
 c=mix(c,shield,mask(h-1.,w*7.));
 c=elytron(c,p,1.,w,rim,fire);
 vec2 joint=p-vec2(.646,-.116);
 c=mix(c,dark+rim*(.13+.47*grain)*exp2(-3600.*norm2(joint-vec2(.014,-.009))),mask(oval(joint,vec2(.037,.021)),w));
 return c+fire*(.32*exp2(-31.*norm2(p-vec2(.014,.138)))+.026*exp2(-4.*norm2(p)));
}
void main(){
 t=TAU*fract(uTime/3.);
 lockPhase=(1.-uOpen)*smoothstep(.09,.385,t/TAU)*mask(t/TAU-.89,.106);
 energy=uLightMode==1?.075:1.;
 float scale=uCamMode==1?.4:1.;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)/uResolution.y*scale;
 aa=scale/uResolution.y;
 vec2 lamp=vec2(.224,-.027)+vec2(.068*cos(t)+.011*sin(3.*t),.046*sin(2.*t)+.027*cos(t));
 p+=uCamMode==1?lamp+vec2(-.046,.092):vec2(0);
 float b=energy*pulse(-1.27,0.);
 vec3 bg=woods(p);
 if(uLightMode==2)bg*=vec3(2.7,1.24,.68)*(.96-.84*p.x);
 vec3 c=grass(swarm(bg,p),p,lamp,b);
 c=insect(c,rot(-2.31+.153*sin(t-.46))*(p-lamp)/.212,b,aa/.212);
 c*=1.-.49*smoothstep(.19,.81,length(p));
 c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
 c=pow(clamp(c,.00025,1.),vec3(.4545));
 c=clamp(c+.013*(hash(gl_FragCoord.xy)-.5),.019,1.);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
