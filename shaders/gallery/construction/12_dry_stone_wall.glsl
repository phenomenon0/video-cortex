#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-12-dry-stone-wall
// Field wall | irregular limestone flags, tight bearing beds and tilted coping stones.
// WebGL2: draw a fullscreen triangle. Set uResolution to the viewport in pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;
vec2 screen(){return (gl_FragCoord.xy-.5*uResolution)/max(1.,min(uResolution.x,uResolution.y));}
float rnd(vec2 id){
    uvec2 p=uvec2(ivec2(floor(id)));
    uint v=p.x*1597334677u ^ p.y*3812015801u ^ 1013904223u;
    v=(v^(v>>16u))*2246822519u;
    return float(v^(v>>13u))*(1./4294967296.);
}
float noiseAt(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(rnd(i),rnd(i+vec2(1,0)),f.x),mix(rnd(i+vec2(0,1)),rnd(i+1.),f.x),f.y);
}
float fb(vec2 p){
    mat2 m=mat2(1.74,1.01,-1.01,1.74);
    return .55*noiseAt(p)+.27*noiseAt(m*p+11.)+.13*noiseAt(m*m*p-7.)+.05*noiseAt(m*m*m*p+29.);
}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
// Filmic curve by Krzysztof Narkowicz.
vec3 film(vec3 x){return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));}
float bed(float x,float i){
 return .47*i+.122*(noiseAt(vec2(i*23.,x*1.24))-.5)+.11*(rnd(vec2(i,67))-.5)+.044*sin(2.8*x+i*2.2)+.02*(noiseAt(vec2(x*7.,i))-.5);
}
float boundary(float c,float r,float f){
 return c+.34*(rnd(vec2(c,r))-.5)+.24*f*(rnd(vec2(c,r)+57.)-.5);
}
// Relief, stone key and clearance to the nearest joint
vec3 wall(vec2 p){
 float cope=bed(p.x,3.);
 bool cap=p.y>=cope;
 float row=min(2.,floor(p.y/.47));
 if(p.y<bed(p.x,row))row--;
 else if(p.y>=bed(p.x,row+1.))row++;
 float low=cap?cope:bed(p.x,row),high=bed(p.x,row+1.);
 float f=cap?(p.y-cope)*.59:clamp((p.y-low)/(high-low),0.,1.)-.5;
 float w=cap?.41:1.;
 float x=cap?(p.x+.31*(p.y-cope))/w:p.x+.5*mod(row,2.);
 if(cap) row=13.;
 float c=floor(x);
 if(x<boundary(c,row,f))c--;
 else if(x>boundary(c+1.,row,f))c++;
 float l=(x-boundary(c,row,f))*w,r=(boundary(c+1.,row,f)-x)*w;
 float h=rnd(vec2(c,row)+32.);
 if(cap) high=cope+.31+.33*fract(h*7.)+.47*(l-r)*(fract(h*23.)-.5)+.07*(noiseAt(vec2(p.x*8.,h))-.5);
 else if(h>.68){
   float mid=mix(low,high,.34+.28*fract(h*21.))+.014*sin(6.*p.x+row);
   if(p.y>mid){low=mid;h=fract(h+.43);}else high=mid;
 }
 vec2 q=p+h*37.;
 float a=min(l,r),b=min(p.y-low,high-p.y);
 // Clip each corner independently, including where two cuts meet on thin flags.
 vec4 cut=vec4(l,l,r,r)*.68+vec4(p.y-low,high-p.y,p.y-low,high-p.y)*.72;
 cut-=.012+.081*fract(h*23.+vec4(.99,.34,.61,.12));
 float d=min(min(a,b),min(min(cut.x,cut.y),min(cut.z,cut.w)));
 d+=.024*(noiseAt(q*16.)-.5)+.012*(noiseAt(q*49.)-.5);
 float face=.32+.135*fract(h*47.)+.115*(l-r)*(h-.5)
     +.123*(fb(rot(h*3.)*q*4.)-.5)+.031*abs(noiseAt(rot(.35)*q*vec2(7,14))-.55);
 float z=face-max(0.,.083-d)*(.38+.54*fract(h*17.))-max(0.,.042-d)*1.08-max(0.,.018-d)*7.4;
 if(cap && d<-.012 && p.y>cope+.045)z=-1.;
 else z=max(z,.119+.062*noiseAt(p*vec2(9,24)));
 return vec3(z,h,d);
}
float relief(vec2 p){
 return .012*abs(fb(p*vec2(13,29))-.52)+.003*noiseAt(p*85.)+.0019*noiseAt(p*206.)+.0011*noiseAt(p*397.);
}
vec3 render(vec2 uv){
 float t=6.2831853*fract(uTime/3.);
 vec3 light=normalize(vec3(-1.08+.95*sin(t),.87+.28*cos(t),.41+.15*sin(t)));
 if(uLightMode==2)light=normalize(vec3(.97,.38,.18));
 if(uLightMode==3)light=normalize(vec3(-.43,.84,-.36));
 vec2 p=rot(-.052)*uv*(uCamMode==1?1.38:3.89)+vec2(.07,uCamMode==1?.38:.82);
 vec2 view=vec2(.095,.068);
 float z=.67;
 vec3 hit;
 for(int i=0;i<70;i++){
   hit=wall(p+view*z);
   if(hit.x>=z)break;
   z-=.010;
 }
 if(z<0.){
   float y=uv.y+.07*fb(uv*vec2(4.,12.));
   vec3 sky=mix(vec3(1.52,1.18,.77),vec3(.23,.52,.77),smoothstep(.26,.56,y));
   float hill=.251+.192*fb(vec2(uv.x*2.7,12.));
   sky=mix(sky,vec3(.225,.318,.36)*(.74+.47*fb(uv*vec2(12.,28.))),1.-smoothstep(hill-.009,hill+.009,uv.y));
   hill=.206+.171*fb(vec2(uv.x*4.,18.))+.04*fb(vec2(uv.x*37.,2.));
   sky=mix(sky,mix(vec3(.05,.089,.073),vec3(.25,.255,.105),fb(uv*vec2(13,30))),1.-smoothstep(hill-.012,hill+.012,uv.y));
   return sky*(.91+.16*sin(t));
 }
 float dz=.005;
 for(int i=0;i<6;i++){
   z+=dz;
   if(wall(p+view*z).x<z)z-=dz;
   dz*=.5;
 }
 p+=view*z;
 hit=wall(p);
 float h=hit.y;
 vec2 q=rot(.28*h-.14)*p+h*37.;
 vec2 e=vec2(.0025,0.);
 vec2 g=vec2(wall(p+e.xy).x-wall(p-e.xy).x,wall(p+e.yx).x-wall(p-e.yx).x);
 g+=vec2(relief(q+e.xy)-relief(q-e.xy),relief(q+e.yx)-relief(q-e.yx));
 vec3 n=normalize(vec3(-g,.005));
 float sh=1.;
 for(int j=1;j<=22;j++){
   float s=.009*float(j)+.00145*float(j*j);
   float gap=z+.006+s*light.z-wall(p+s*light.xy).x;
   sh=min(sh,smoothstep(-.09,.09,gap/s));
 }
 float ao=.29+.71*smoothstep(.125,.34,z);
 float overhang=wall(p+vec2(.015,.084)).x-z;
 ao*=1.-.46*smoothstep(.01,.18,overhang);
 // Sample fractured returns in depth and along the exposed edge.
 float side=1.-smoothstep(.14,.50,n.z);
 vec2 sideUV=mix(vec2(p.x,z),vec2(p.y,z),smoothstep(.4,.8,abs(n.x)));
 float fracture=fb(sideUV*vec2(95,18)+h*43.);
 n=normalize(n+side*vec3(0.,.34*(fracture-.5),.72*(fracture-.5)));

 q+=vec2(.15,-.13)*z;
 float grit=fb(q*43.),grain=noiseAt(q*217.);
 grit=mix(grit,fracture,side);
 grain=mix(grain,noiseAt(sideUV*vec2(264,41)),side);
 float stain=fb(q*5.);
 vec3 stone=mix(vec3(.092,.105,.115),vec3(.44,.312,.184),.77*fract(h*31.)+.23*stain);
 stone*=.96+1.03*(grit-.5)+.81*(grain-.5)+.7*(stain-.5);
 float stratum=fb(q*vec2(6.,33.)+stain);
 stone*=.73+.48*stratum+.31*smoothstep(.67,.78,stratum+.16*grain);
 float lichen=fb(q*6.+12.)+.36*(grit-.5)+.18*(grain-.5);
 stone=mix(stone,mix(vec3(.23,.27,.097),vec3(.57,.61,.397),grain)*(.36+grit),smoothstep(.71,.78,lichen+.036*n.y-.105*side));
 vec3 ambient=vec3(.255,.324,.445)*(.77+.3*n.y)*ao;
 vec3 sun=vec3(1.35,1.06,.74)*sh*max(0.,dot(n,light));
 return stone*(ambient+sun);
}
void main(){
 vec2 uv=screen();
 vec2 px=vec2(.23,.29)/min(uResolution.x,uResolution.y);
 vec3 col=film(.5*(render(uv+px)+render(uv-px)));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
