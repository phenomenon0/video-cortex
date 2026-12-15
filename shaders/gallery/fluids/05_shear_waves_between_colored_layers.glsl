#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;

// 943  |  Cinnabar
float noise2(vec2 p){
 ivec2 i=ivec2(floor(p));
 vec2 f=fract(p); f=f*f*(3.-2.*f);
 uvec4 a=uint(i.x)*1597334677u+uint(i.y)*3812015801u+uvec4(0u,1597334677u,3812015801u,1114383182u);
 a=(a^(a>>16))*2246822519u;
 a^=a>>13;
 vec4 h=vec4(a)*(2./4294967296.)-1.;
 vec2 s=mix(h.xz,h.yw,f.x);
 return mix(s.x,s.y,f.y);
}
float cloud(vec2 p){
 float v=0.,w=.55;
 for(int i=0;i<4;i++){
  v+=w*noise2(p);
  p=mat2(1.67,1.23,-1.23,1.67)*p+11.6;
  w*=.54;
 }
 return v;
}
vec2 roll(vec2 p,vec2 c,float r,float a){
 vec2 d=p-c;
 float b=a*exp(-dot(d,d)/(r*r));
 return c+mat2(cos(b),sin(b),-sin(b),cos(b))*d;
}
vec3 film(vec3 x){
 return sqrt(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.));
}
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 float t=6.2831853*fract(uTime/3.);
 float k=.5-.5*cos(t);
 vec2 p=uCamMode==1?uv*.4+vec2(.055,.014):uv;
 p.y-=.115*p.x+.038*sin(6.*p.x+.45*sin(t));
 vec2 current=p-vec2(.09*k*clamp(p.y*6.,-1.,1.),.018*sin(t));
 vec2 bend=.048*vec2(noise2(current*4.),noise2(current*4.+34.));
 // Transport small eddies separately from the bulk displacement.
 bend+=.009*vec2(cloud(15.*current),cloud(15.*current+17.));
 vec3 col=vec3(0.);
 float lit=exp(-4.7*dot(uv-vec2(-.18,.14),uv-vec2(-.18,.14)));
 for(int j=0;j<2;j++){
 float z=float(j);
 vec2 q=p+bend+vec2(.035*sin(t+.9),.012*z);
 q=roll(q,vec2(-.535,-.02),.17,1.7+5.8*k+.6*z+.8*sin(t));
 q=roll(q,vec2(.511,.016),.14,2.+6.5*k+z-.9*sin(t));
 q=roll(q,vec2(.03,.0),.237,1.2+(8.9-3.6*uOpen)*k-.56*z);
 q=roll(q,vec2(.29,-.064),.063,2.+3.*k);
 q=roll(q,vec2(-.283,.061),.085,3.+3.*k);
 q=roll(q,vec2(.13,.12),.044,1.9*k);
 q=roll(q,vec2(-.092,-.094),.053,2.8*k);
 q.y+=.033*noise2(q*6.+3.)+.027*sin(13.*q.x+sin(t)*.4);
 q.x-=.24*k*q.y*inversesqrt(.02+q.y*q.y);
 vec2 s=q*vec2(6.,26.);
 float plume=cloud(s);
 float spread=length(fwidth(s));
 float silk=cloud(s*vec2(2.,4.)+plume)*(.45+.55*z)/(1.+spread*2.);
 float h=q.y+.021*plume+.005*silk;
 float dye=smoothstep(-.003,.003,h);
 float rim=exp(-abs(h+.012)*(31.+90.*z));
 float vein=noise2(s*vec2(6.,16.)+plume*2.)/(1.+spread*9.);
 float flake=noise2(q*390.)*.65+.35*noise2(q*671.);
 float dust=smoothstep(.46,.92,flake)/(1.+spread*6.);
 float dens=exp(2.1*plume+1.35*silk+.52*vein-abs(h)*5.);
 vec3 oil=mix(vec3(.68,.062,.009),vec3(.004,.17,.214),dye);
 vec3 tint=mix(vec3(1.,.55,.15),vec3(.3,.96,1.),dye);
 vec3 ink=oil*dens*(.23+lit)+tint*rim*(1.6+silk);
 ink+=tint*(max(0.,silk+.38*vein-.13)*dens+dust*(.35+lit)*(.4+dens));
 ink+=vec3(1.,.76,.4)*exp(-abs(h+.026+.004*plume)*460.)*(.55+.5*plume);
 if(uLightMode==2)ink*=.21+1.7*smoothstep(-.4,.55,uv.x+silk);
 if(uLightMode==3)ink*=.28+2.4*exp(-abs(h)*9.);
 col=mix(col,ink,1.-z*clamp(.28-.19*plume-.29*silk-.22*rim,.04,.65));
 }
 col=film(col+vec3(.006,.011,.019));
 if(uLightMode==1)col=vec3(dot(col,vec3(.299,.587,.114)));
 fragColor=vec4(col,1.);
}
