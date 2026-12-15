#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float PI=3.14159265;
float sat(float x){return clamp(x,0.,1.);}
float hash(vec2 p){
 vec3 a=fract(p.xyx*vec3(.1031,.103,.0973));
 a+=dot(a,a.yzx+33.33);return fract((a.x+a.y)*a.z);
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float top(float x){return .152+.109*(1.-exp(-10.*abs(x)))-.069*abs(x);}
float slope(float x){return sign(x)*(1.09*exp(-10.*abs(x))-.069);}
float px;
float line(float d,float r){return 1.-smoothstep(r-px*.52,r+px*.52,abs(d));}
// miniature letterpress
float type(vec2 p){
 vec2 q=p*vec2(82,36);
 float row=floor(q.y);
 float id=hash(vec2(row,5));
 q.x+=id+.46*sin(row*21.);
 vec2 uv=fract(q);
 float k=hash(floor(q));
 if(hash(vec2(floor(q.x*.18),row))<.09||k<.155||p.x>.68-(id>.85?.32*id:0.))return 0.;
 float y=uv.y-.21;
 uv.x+=.07*(k-.5)-.09*y;
 float stem=min(abs(uv.x-.18),abs(uv.x-.81));
 float d=max(stem-.085,max(-y,y-(k>.73?.65:.45)));
 float bowl=abs(length((vec2(uv.x,y)-vec2(.49,.23))*vec2(.64,1.))-.21)-.052;
 d=min(d,k>.53?max(abs(uv.x-.5)-.47,abs(y)-.046):bowl);
 d=min(d,max(abs(y-.37)-.043,abs(uv.x-.47)-.38));
 return (1.-.29*k)*mix(.39,1.-smoothstep(-.42*px*60.,.42*px*60.,d),sat(1.25-95.*px));
}
float fern(vec2 p){
 float ink=0.;
 for(int j=-1;j<=1;j++){
 float a=float(j)*.58;
 vec2 q=mat2(cos(a),-sin(a),sin(a),cos(a))*(p-vec2(0,-.39));
 q/=j==0?1.:.72;
 q.x+=.114*q.y*q.y;
 float y=q.y;
 if(y<0.||y>.83)continue;
 ink=max(ink,line(q.x,.003*(1.-y)));
 float h=(y-.42*abs(q.x)) * 28.+step(0.,q.x)*.55;
 float t=floor(h)/28.;
 float seed=hash(vec2(floor(h),sign(q.x)+float(j)*4.));
 if(t<.11||t>.787)continue;
 float x=abs(q.x)/((.84+.25*seed)*.164*sqrt(max(.001,sin(4.52*(t-.11)))));
 float v=fract(h)-.5+.14*sin(5.*x+seed)-.13*x*x;
 float w=(.315+.092*seed)*sqrt(max(0.,sin(PI*sat(x))));
 float edge=line(v/28.,1.09*w/28.)*(1.-smoothstep(.96,1.,x));
 ink=max(ink,edge*(.76+.15*sin(106.*x-6.*abs(v))+.17*line(v,.07)));
 }
 return ink;
}
float printInk(vec2 uv,float side){
 vec2 p=uv-vec2(.51,0);
 float ink=0.;
 if(abs(p.x)<.34){
 if(side>0.)ink=fern(p);
 else if(abs(p.y)<.49)ink=type(vec2(.34-p.x,p.y+.49));
 if(abs(p.y)>.522&&abs(p.y)<.56)ink=max(ink,line(abs(p.y)-.536,.00086));
 if(abs(p.y-.575)<.011&&abs(p.x)<.09)ink=max(ink,type(p+vec2(.34,.435)));
 }
 return ink;
}
float sun(vec2 p){
 float n=noise(p*3.7)+.48*noise(9.*p)+.2*noise(18.*p);
 return (.14+.86*smoothstep(.58,.95,n+.24-.54*length(p-vec2(.31,.04))))*
 (.18+.82*smoothstep(-.9,-.56,p.x-.42*p.y));
}
vec3 film(vec3 x){return pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));}
void main(){
 float phase=fract(uTime/3.);
 // Both resting states resolve to the same bound spread.
 float turn=smoothstep(0.,.91,phase+.134*sin(PI*phase));
 turn=mix(turn,.5+.062*sin(2.*PI*phase),sat(uOpen));
 float a=PI*turn,b=sin(a),c=cos(a);
 vec2 V=vec2(.47,-1.06);
 vec2 L=uLightMode==2?vec2(-2.4,.44):uLightMode==3?vec2(-.35,1.85):vec2(-.76,.56);
 vec2 r=normalize(vec2(-V.y,V.x));
 px=(uCamMode==1? .77:2.085)/uResolution.y;
 vec2 screen=(gl_FragCoord.xy-.5*uResolution)*px;
 if(uCamMode==1)screen+=vec2(-.23,.117);
 vec2 P=r*screen.x-normalize(V)*screen.y*sqrt(1.+dot(V,V))-V*.421;
 vec3 hit=vec3(P,0.),N=vec3(0,0,1);
 int mat=0;
 vec2 cover=P+V*.049;
 if(max(abs(cover.x)-1.041,abs(cover.y)-.73)<0.){mat=1;hit=vec3(cover,.049);}
 float z=(-.69-P.y)/V.y;
 if(z>.049&&z<.27){
 vec2 q=P+V*z;
 if(abs(q.x)<=1.&&z<top(q.x)){hit=vec3(q,z);mat=2;N=vec3(0,-1,0);}
 }
 z=(1.-P.x)/V.x;
 if(z>.049&&z<top(1.)&&abs(P.y+V.y*z)<.69){hit=vec3(1,P.y+V.y*z,z);mat=2;N=vec3(1,0,0);}
 z=.235;
 for(int i=0;i<9;i++)z=top(P.x+V.x*z);
 vec2 q=P+V*z;
 if(abs(q.x)<1.&&abs(q.y)<.69){hit=vec3(q,z);N=normalize(vec3(-slope(q.x),0,1));mat=3;}
 vec2 uv=vec2(abs(hit.x),hit.y);
 vec2 base=hit.xy-L*hit.z;
 float shade=1.,face=sign(hit.x);
 vec2 prev=vec2(0,.152);
 float bend=b*(2.13+.67*cos(a));
 float twist=-.16*b*b;
 float lift=smoothstep(.0,.11,b);
 vec2 st=prev.xx-prev.yy*vec2(V.x,L.x);
 float receiver=hit.z;
 // Project each ruled strip along both the view and sunlight.
 // The receiving point stays fixed while the closest sheet hit changes.
 if(b>.0001 && (abs(P.x+.47*.5)<1.25 || abs(base.x)<1.35+abs(L.x))){
 for(int i=0;i<24;i++){
 float s=(float(i)+.5)/24.;
 float g=slope(s);
 float ang=a+bend*(.50-s)+atan(g)*c;
 ang=mix(ang,PI*.5,b*b*exp(-13.*s));
 float t=s+.5/24.;
 vec2 next=prev+vec2(cos(ang),sin(ang))/24.;
 next+=c*(1.-inversesqrt(1.+g*g))*vec2(1.,g)/24.;
 vec2 en=next.xx-next.yy*vec2(V.x,L.x)+twist*t*t*(vec2(P.y,base.y)+next.y*vec2(V.y,L.y));
 vec2 f=(vec2(P.x,base.x)-st)/(en-st+1e-8);
 if(f.x>=0.&&f.x<=1.){
 float h=mix(prev.y,next.y,f.x),y=P.y+V.y*h;
 if(h>hit.z&&abs(y)<.69&&b>.001){
 hit=vec3(P.x+V.x*h,y,h);mat=4;
 float u=(float(i)+f.x)/24.;
 float theta=a+bend*(.5-u)+atan(slope(u))*c;
 theta=mix(theta,PI*.5,b*b*exp(-13.*u));
 N=normalize(vec3(-sin(theta),twist*u*u*sin(theta),cos(theta)+2.*twist*u*y));face=sign(dot(N,vec3(V,1)));N*=face;
 uv=vec2((float(i)+f.x)/24.,y);
 }}
 float h=mix(prev.y,next.y,sat(f.y));
 float dist=max(abs(base.y+L.y*h)-.69,abs(base.x-mix(st.y,en.y,sat(f.y))));
 if(h>receiver)shade=min(shade,smoothstep(0.,.003+.088*(h-receiver),dist));
 prev=next;st=en;
 }
 }
 shade=mix(1.,shade,lift);
 float grain=hash(gl_FragCoord.xy)-.5;
 vec2 p=hit.xy;
 float light=sun(p-L*hit.z);
 if(mat>=3)light=mix(light,1.,(mat==3?1.:1.-lift)*.48*smoothstep(.15,.46,p.x)*smoothstep(.02,.54,.69-abs(p.y)));
 if(mat==4)light=mix(light,.67+.33*light,lift*smoothstep(.21,.74,hit.z));
 vec3 albedo=vec3(.9,.755,.53),ambient=vec3(.073,.092,.13);
 float ao=1.,trans=0.;
 float nd=dot(N,normalize(vec3(L,1)));
 if(mat==0){
 float w=p.x+.27*p.y+.065*noise(p*vec2(4,2));
 float wood=noise(vec2(w*72.,p.y*3.))+.48*noise(vec2(w*254.,p.y*10.));
 albedo=vec3(.146,.063,.027)*(.46+wood*.56);
 albedo+=vec3(.056,.042,.031)*smoothstep(-.5,1.,p.y)*noise(vec2(w*23.,p.y*2.));
 
 float d=max(abs(p.x)-1.04,abs(p.y)-.73);
 ao=.15+.85*smoothstep(0.,.28,d);
 light*=smoothstep(-.01,.02,max(abs(p.x+.18*L.x)-1.,abs(p.y+.18*L.y)-.69));
 }else if(mat==1){
 albedo=vec3(.105,.023,.011)*(.7+.6*noise(p*180.));
 ao=.54;
 }else if(mat==2){
 float t=(hit.z-.05)/(top(p.x)-.05);
 float layers=noise(vec2(6.*p.x+8.*p.y,t*46.+.22*noise(p*6.)));
 albedo*=(.31+.68*layers)*(.79+.21*noise(vec2(t*137.,1.2*p.x)));
 ambient*=vec3(2.6,2.02,1.55);
 albedo*=1.-.36*smoothstep(.83,1.,noise(vec2(3.*p.x,t*20.)));
 ao=.35+.65*t;
 }else{
 float ink=printInk(uv,face);
 // Long flax inclusions and scattered oxidation in the margins
 float fleck=noise(uv*vec2(41,370));
 albedo*=.943+.118*fleck;
 albedo*=1.-vec3(.08,.21,.34)*smoothstep(.82,1.09,noise(uv*48.)+.13*fleck);
 
 float edge=min(1.-uv.x,.69-abs(uv.y));
 albedo*=1.-vec3(.05,.12,.24)*exp(-edge*22.)*(.62+noise(uv*72.));
 albedo*=1.-.14*smoothstep(.8,1.,noise(uv*167.));
 float paper=noise(uv*113.)*.12+noise(uv*9.)*.09;
 albedo*=vec3(1,.98,.95)*(.89+paper)*(1.-.94*ink);
 ao=.27+.73*smoothstep(.0,.112,uv.x);
 if(mat==4){
 shade=1.;
 trans=.39*(sqrt(nd*nd+.048*lift)-nd);
 nd=.5*(sqrt(nd*nd+.048*lift)+nd);
 ao*=1.-.33*lift*(1.-smoothstep(.15,.55,hit.z));
 albedo*=1.-.24*lift*printInk(uv,-face);
 albedo+=vec3(.08,.057,.026)*lift*smoothstep(.993,1.,uv.x);
 }else{
 ao*=.64+.36*shade;
 ambient+=vec3(.092,.046,.012)*lift*(1.-shade)*exp(-uv.x*3.);
 }
 }
 // A silk marker caught under the page block, rolling over the leather lip
 if(mat<=2 && p.y<-.68){
 float v=-.56916-P.y;
 float x=P.x+.25858+.31*v+.014*sin(v*18.);
 float end=.318+.42*abs(x);
 float d=max(abs(x)-.030,end*(-1.)+v);
 if(mat!=2||hit.z<.114){
 ao*=.51+.49*smoothstep(-.004,.017,d);
 if(d<0.){
 float roll=.5+.5*cos(x*84.+v*9.);
 albedo=vec3(.32,.012,.009)*(.55+.58*roll+.18*sin(1280.*x));
 albedo+=vec3(.22,.065,.021)*line(abs(x)-.026,.001);
 ambient=vec3(.24,.16,.1);
 ao=1.;
 light=.11+.45*exp(-850.*(v-.061)*(v-.061));
 nd=.64;
 shade=1.;
 }
 }
 }
 vec3 col=albedo*(ambient*ao+light*(.063+.937*shade)*(vec3(2.22,1.61,.92)*max(0.,nd)+vec3(3.1,1.69,.63)*trans)*(.46+.54*ao));
 if(mat==4)col+=vec3(.42,.237,.068)*lift*light*(1.-smoothstep(0.,.006,min(.69-abs(uv.y),1.-uv.x)));
 col*=1.-.23*dot(screen,screen);
 col=film(max(col,vec3(.0028)))+.033*grain;
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1);
}
