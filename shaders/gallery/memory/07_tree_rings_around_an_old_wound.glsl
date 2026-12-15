#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;

// Four lattice values from one affine index and a binary scramble.
float n(vec2 p){
 vec2 i=floor(p),f=p-i; f=f*f*(3.-2.*f);
 uint k=uint(int(i.x))*1597334677u+uint(int(i.y))*3812015801u;
 uvec4 h=k+uvec4(0u,1597334677u,3812015801u,1114383182u);
 h=(h^(h>>16u))*2246822519u;
 vec4 v=vec4(h)*(1./4294967296.);
 return mix(mix(v.x,v.y,f.x),mix(v.z,v.w,f.x),f.y)-.5;
}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
vec3 film(vec3 x){return sqrt(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.));}
void main(){
 float t=6.2831853*fract(uTime/3.);
 float season=.5-.5*cos(t+.35);
 float zoom=uCamMode==1?.4:1.;
 vec2 p=(2.*gl_FragCoord.xy-uResolution)/uResolution.y*zoom;
 p+=uCamMode==1?vec2(.18,.08):vec2(0);
 vec2 q=mat2(.966,-.259,.259,.966)*(p+vec2(.85,.19));
 float g=n(p*4.)+.47*n(p*9.1)+.215*n(p*20.)+.09*n(p*43.);
 float grain=n(p*185.)+.58*n(p*381.)+.35*n(p*729.);
 float r=length(q)+.027*g+.023*n(p*2.8)+.0013*grain;
 float a=atan(q.y,q.x+.000001)+.028*g;
 float x=r-.88;
 float gap=max(0.,.535-sqrt(sq(a-.045)+sq(.012+.47*max(x-.16,0.))));
 float front=.11+mix(1.36,.35,uOpen)*season*season;
 front=max(.055,front);
 // Chord to the nearest surviving cambium endpoint, through fourth order.
 float age=sqrt(x*x+.88*max(r,0.)*sq(gap)*(1.-sq(gap)/12.));
 float post=step(0.,x);
 float year=mix(x,age,post);
 float rim=front-age;
 float live=smoothstep(-.003,.003,max(-x,rim));
 // Entrapped bark, widest at the join and feathering down the old surface.
 float chips=n(p*34.)+.62*n(p*82.)+.23*grain;
 float cut=abs(a-.045+.018*chips+.035*g);
 float width=.014+.182*bell(cut*6.)+.047*g+.019*chips+.052*bell((cut-.145)*12.)*smoothstep(-.1,.12,a);
 float d=min(.47-cut,min(x+.012*chips,width-x));
 float scar=smoothstep(-.004,.004,d);
 float y=year*27.;
 y+=1.69*n(vec2(y*.31,14.))+ .33*n(vec2(y*.81,12.))+.34*g;
 float f=fract(y);
 float fall=smoothstep(.49,1.,f);
 float line=bell((f-.92)*10.);
 float stripe=fract(floor(y)*.61803)-.5;
 float rays=n(vec2(a*265.,r*6.));
 float pores=n(vec2(y*6.,a*115.));
 // Scattered large earlywood vessels and medullary rays.
 float pits=smoothstep(.23,.44,pores)*bell((f-.21)*4.);
 float streak=smoothstep(.25,.44,rays);

 float wood=(1.-.39*fall-.26*line+.24*stripe+.29*streak-.58*pits+.13*pores+.24*grain+.22*g);
 vec3 color=mix(vec3(.46,.155,.047),vec3(.96,.56,.225),clamp(.4+.49*n(p*2.8)+.35*g+.27*post-.29*bell(x*5.),-.17,1.));
 color*=wood*mix(.56,1.,smoothstep(0.,.64,r));
 float split=abs(q.y-.035*r+.027*g+.005*grain);
 float check=1.-smoothstep(.001,.008,split+.025*smoothstep(.24,.81,abs(x)));
 color*=1.-.91*check;
 color*=1.-.75*bell(d*23.);
 // Laminated splinters left in the narrow pocket.
 float rind=n(vec2(x*87.+2.7*chips,a*14.));
 float flake=smoothstep(.09,.36,rind+.35*grain);
 vec3 bark=vec3(.024,.009,.004)*exp(1.9*chips+1.8*rind);
 bark+=vec3(.14,.058,.017)*flake*(.68+chips);
 color=mix(color,bark,scar);
 
 float inset=min(max(-x,rim),-d+.004);
 float h=.00068*fall+.00077*grain-.002*pits+.0009*pores+.0008*rays+.005*g-.004*check;
 h=mix(h,.005*chips+.007*rind+.002*flake-.015,scar);
 h+=.011*smoothstep(-.003,.042,inset);
 h=mix(.004*chips-.12,h,live);
 color=mix(vec3(.022,.024,.026)*exp(1.1*chips+g),color,live);
 vec3 N=normalize(vec3(-dFdx(h),-dFdy(h),2.*zoom/uResolution.y));
 vec3 L=normalize(vec3(-.76,.68,.68+.15*sin(t)));
 if(uLightMode==2)L=normalize(vec3(.88,.38,.19));
 if(uLightMode==3)L=normalize(vec3(.25,1.,.31));
 float key=max(0.,dot(N,L));
 float spec=pow(max(.00001,dot(N,normalize(L+vec3(0,0,1)))),35.);
 float pool=exp(-1.16*dot(p-vec2(.14,.22),p-vec2(.14,.22)));
 vec3 c=color*(vec3(.065,.078,.105)+vec3(1.38,1.13,.89)*key*pool)+.12*spec*pool*live*(1.-.85*scar);
 if(uLightMode==3)c+=color*vec3(2.,.67,.15)*bell(inset*14.)*live;
 c=film(max(c,0.)+.004);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
