#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
float px;
float h(vec2 p){
 uvec2 q=uvec2(ivec2(p));
 uint a=q.x*19990303u+q.y*3266489917u;
 a=(a^(a>>16))*2246822519u;
 return float(a^(a>>13))*2.3283064e-10;
}
float n(vec2 p){
 vec2 i=floor(p),f=p-i; f=f*f*(3.-2.*f);
 return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+1.),f.x),f.y);
}
float fb(vec2 p){return .54*n(p)+.26*n(p*2.13)+.14*n(p*4.32)+.06*n(p*9.3);}
float sq(float x){return x*x;}
float s(float a,float b,float x){return smoothstep(a,b,x);}
float cover(float x){return 1.-s(-px,px,x);}
float g(float x){return exp2(-x*x);}
float profile(float y,bool tall){
 if(tall)return .084+.058*s(-.13,.25,y)-.107*s(.21,.476,y)+.005*s(.52,.625,y)+.009*g((y-.622)*136.)-.014*g(y*95.);
 return .052+.099*sqrt(max(.0,1.-sq((clamp(y,.0,.3)-.133)/.165)))*(1.-s(.208,.306,y))+.016*g((y-.378)*111.)-.013*g(y*92.);
}
float bottle(vec2 q,bool tall){
 return max(abs(q.x)-profile(q.y,tall),max(-q.y,q.y-(tall?.63:.39)));
}
vec3 vase(vec3 bg,vec2 q,bool tall,float sun){
 float H=tall?.63:.39;
 if(abs(q.x)>.16 || q.y>H+.009 || q.y<-.018)return bg;
 float r=profile(q.y,tall),x=clamp(q.x/r,-1.,1.),z=sqrt(max(.0,1.-x*x));
 float y=q.y+.012*z*(1.-s(.0,.08,q.y));
 float d=max(abs(q.x)-profile(y,tall),max(-y,q.y-H));
 if(d>px && abs(q.y-H)>.007)return bg;
 float clay=fb(vec2(78.,135.)*q),ring=n(vec2(5.,430.)*q);
 // Local iron specks and opalescent pooling in the glaze
 float fleck=n(q*374.+clay*.5);
 float pool=n(vec2(q.x*108.,q.y*32.)+clay);
 float slope=(profile(y+.0006,tall)-profile(y-.0006,tall))*833.;
 vec3 N=normalize(vec3(x,-slope+.05*(ring-.5),z)+.038*(clay-.5)+.014*(fleck-.5));
 vec3 L=normalize(vec3(-.86,.62,.43));
 float diffuse=max(0.,dot(N,L));
 vec3 body=tall?vec3(.026,.155,.144):vec3(.48,.125,.03);
 body*=.32+clay*.82+.23*ring+.18*pool;
 body=mix(body,vec3(.026,.012,.006),.86*s(.82,.93,fleck));
 float tide=y-(tall?.267:.172)+.042*pool+.013*clay;
 body=mix(body,tall?vec3(.14,.427,.332):vec3(.64,.293,.058),(.23+.7*pool)*s(.025,.063,tide)*s(.4,.8,clay));
 body+=vec3(.48,.29,.085)*s(.79,.96,fleck)*s(.49,.73,pool);
 float bend=(.43-q.y)*.17*r*z;
 float band=abs(y+bend-H*(tall?.77:.855));
 body=mix(body,vec3(.78,.48,.17),.87*cover(min(min(band-.002,abs(band-.008)-.0008),abs(y+bend-H+.007)-.003)));
 body=mix(vec3(.22,.115,.055),body,s(.009,.014,y));
 vec3 c=body*(vec3(.075,.109,.146)+sun*diffuse*vec3(1.25,.94,.64)+.22*max(N.x,0.)*vec3(1.,.58,.26));
 vec3 R=reflect(vec3(0,0,-1),N);
 float X=R.x+.045*(clay-.5),Y=R.y;
 float win=s(.56,.68,-X)*(1.-s(.31,.72,Y))*s(-.48,-.13,Y)*s(-.25,.12,R.z);
 win*=.17+.83*s(.014,.043,abs(X+.849))*s(.012,.063,abs(Y-.172));
 c+=vec3(1.,.91,.71)*win*(.13+.86*g((X+.761)*25.))*(.42+sun)*(.18+clay)*(.77+.4*fleck);
 c+=vec3(.39,.59,.64)*g((R.x-.64)*8.)*s(-.1,.3,R.z)*.09;
 c+=vec3(.38,.16,.046)*max(0.,-R.y)*.115;
 c+=vec3(.63,.78,.83)*g((X+.41)*23.)*g((Y-.49)*6.)*s(.22,.58,R.z)*.46;
 c+=vec3(.36,.21,.093)*g((X+.26)*18.)*s(.65,.93,x)*(.4+sun);
 c+=vec3(.67,.421,.132)*g(band*585.)*(.12+.7*g((x+.48)*6.));
 c+=vec3(.34,.23,.13)*sq(sq(1.-z))*.65;
 c*=.32+.68*s(-.01,.04,y);
 // Foreshortened rolled mouth
 float lip=profile(H,tall);
 float e=length(vec2(q.x,(q.y-H)*19.))/lip;
 vec3 rim=mix(vec3(.009,.006,.004),vec3(.48,.286,.092)*(.7-.48*x),s(.64,.82,e));
 c=mix(c,rim,1.-s(.89,1.1,e));
 return mix(bg,c,cover(min(d,(e-1.)*lip*.053)));
}
vec3 printArt(vec2 p,float fiber){
 vec2 a=p+vec2(fiber-.5,n(p*490.)-.5)*.003;
 float y=a.y;
 vec3 ink=mix(vec3(.99,.61,.24),vec3(.015,.21,.32),s(.5,1.09,y));
 float rad=length(a-vec2(-.126,.705));
 ink=mix(ink,vec3(.91,.048,.013),cover(rad-.19));
 float cloud=fb(a*vec2(5.,79.))+.11*n(a*vec2(11.,570.));
 ink=mix(ink,vec3(1.,.85,.59),.77*s(.67,.715,cloud));
 if(y<.305-px){
 float wave=fb(a*vec2(14.,390.));
 vec3 lake=mix(vec3(.016,.105,.175),vec3(.28,.63,.65),wave);
 return mix(lake,vec3(.997,.45,.128),s(.54,.6,wave-abs(a.x+.126)*1.12));
 }
 if(y>.782)return ink;
 float x=a.x-.128;
 float ridge=.751-.79*pow(max(.0,abs(x)-.026),.79)+.024*(fb(vec2(a.x*81.,3.))-.5);
 float flutes=fb(vec2(x/(.83-min(y,.773))*62.,y*13.));
 float snow=ridge-.021-.125*flutes*flutes-.038*n(a*43.);
 vec3 rock=mix(vec3(.113,.29,.37),vec3(.008,.052,.126),s(-.04,.03,x+.08*(flutes-.5)));
 rock*=.55+1.2*flutes;
 rock=mix(rock,vec3(1.,.864,.61)*(.69+.42*flutes),s(snow-.003,snow,y));
 ink=mix(ink,rock,cover(y-ridge));
 float shore=.316+.18*abs(a.x)+.116*(fb(vec2(a.x*11.,12.))-.5)+.024*n(vec2(a.x*450.,21.));
 ink=mix(ink,vec3(.011,.091,.117)*(.3+.94*cloud),cover(y-shore));
 if(y>.305+px)return ink;
 float wave=fb(a*vec2(14.,390.));
 vec3 lake=mix(vec3(.016,.105,.175),vec3(.28,.63,.65),wave);
 lake=mix(lake,vec3(.997,.45,.128),s(.54,.6,wave-abs(a.x+.126)*1.12));
 ink=mix(ink,lake,cover(y-.305));
 return ink;
}
vec3 aces(vec3 x){return (x*(2.51*x+.03))/(x*(2.43*x+.59)+.14);}
void main(){
 float t=6.2831853*fract(uTime/3.);
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 float zoom=uCamMode==1?.4:1.;
 px=zoom/uResolution.y;
 vec2 p=uv*zoom+(uCamMode==1?vec2(-.343,.49):vec2(0.,.5));
 p.y+=p.x*.016;
 float A=-.151-.338*s(-.7,.78,-cos(t));
 float B=.151+.283*s(-.6,.88,-cos(t-.51));
 vec2 a=p-vec2(A,.103),b=p-vec2(B,.093);
 float grain=h(floor(p*1600.))-.5;
 float fiber=n(p*vec2(581.,890.));
 float patina=fb(p*38.);
 float sun=s(-.06,.026,p.y+.53*p.x-.29+.055*sin(t))*(s(.032,.064,abs(p.y+.53*p.x-.96+.032*sin(t))));
 sun*=.12+.88*s(.32,.64,fb(p*5.+.064*vec2(sin(t),cos(t))));
 if(uLightMode==2)sun*=s(-.09,.04,.45-p.y+.7*p.x);
 if(uLightMode==3)sun*=.17;
 vec3 light=vec3(.131,.17,.213)+sun*vec3(.86,.627,.378);
 vec3 c;
 if(p.y>.137){
 float crease=p.x-.296+.003*(patina-.5)+.0005*grain;
 float fold=1.+.13*g((crease-.002)*230.)-.16*g((crease+.002)*140.);
 float dog=p.y+.9*p.x-1.439;
 float edge=min(.595-abs(p.x+.012*p.y),.968-p.y)+.003*(fiber-.5);
 edge=min(edge,-dog);
 float memory=min(bottle(p-vec2(-.151,.103),true),bottle(p-vec2(.151,.093),false));
 float dose=s(-.006,.009,memory)*(.67+.25*patina+.08*fiber)*(1.-uOpen);
 vec3 art=printArt(p,fiber);
 art=mix(art,vec3(.93,.755,.535),dose*vec3(.63,.575,.55));
 art=mix(vec3(1.,.834,.594),art,s(.019,.021,edge));
 art=mix(art,vec3(.95,.81,.61),.46*g(crease*960.));
 art*=fold;
 art*=.81+.31*patina+.105*grain+.084*fiber;
 art=mix(vec3(.088,.051,.03),art,cover(-edge));
 art=mix(art,vec3(.97,.787,.531)*(.62+2.*abs(dog)),s(-.093,-.091,dog)*cover(-edge)*s(.532,.537,p.x));
 // Surface undulations at the paper edge
 art*=1.+.14*g((edge-.007)*137.)*(patina-.35);
 float shade=min(bottle(a-vec2(.105,-.052),true),bottle(b-vec2(.09,-.044),false));
 c=art*mix(vec3(.135,.158,.18),light,s(-.015,.015,shade));
 if(uLightMode==3)c+=art*vec3(1.,.72,.45);
 c*=.5+.5*s(.137,.192,p.y);
 }else{
 float wood=fb(p*vec2(8.,329.)+patina*1.2);
 c=vec3(.376,.148,.047)*light*(.16+wood*1.5)*(.62+.38*s(.038,.047,p.y));
 float sh=min(length(a*vec2(1.,6.))-.088,length(b*vec2(1.,6.))-.097);
 float pooled=min(length((a-vec2(.043,.007))*vec2(.73,3.8))-.091,length((b-vec2(.051,.005))*vec2(.71,3.8))-.099);
 c*=.21+.79*s(-.019,.049,pooled);
 c*=.031+.969*s(-.009,.039,sh);
 c+=vec3(.099,.036,.009)*g(b.x*9.)*g((b.y+.035)*32.)*(.16+sun);
 c+=vec3(.016,.058,.048)*g(a.x*10.)*g((a.y+.044)*27.)*.4;
 c*=.35+.65*s(.0,.02,.137-p.y);
 }
 if(abs(a.x)<.16 && a.y<.64)c=vase(c,a,true,sun);
 if(abs(b.x)<.16 && b.y<.4)c=vase(c,b,false,sun);
 c*=1.-.58*dot(uv,uv);
 c=sqrt(aces(max(c,vec3(.002))))+.014*grain;
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
