#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-13-corduroy
// Wide-wale corduroy | cut filling tufts on a worn trouser-pocket edge.
// WebGL2: draw a fullscreen triangle with uResolution set to the framebuffer size.
precision highp float;
precision highp int;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
uniform vec2 uResolution;
out vec4 fragColor;
const float PI=3.14159265359;
const float TAU=6.28318530718;
float sat(float x) { return clamp(x,0.,1.); }
float sq(float x) { return x*x; }
float hash(vec2 p) {
    vec3 v=fract(p.xyx*vec3(.1031,.11369,.13787));
    v+=dot(v,v.yzx+19.19);
    return fract((v.x+v.y)*v.z);
}
float noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float pixel() { return 2./max(1.,min(uResolution.x,uResolution.y)); }
vec2 field() { return (gl_FragCoord.xy-.5*uResolution)*pixel(); }
mat2 turn(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }
float aa(float d,float footprint) { return 1.-smoothstep(-footprint*.55,footprint*.55,d); }
float band(float phase,float footprint) { return cos(phase)*exp(-.11*sq(min(footprint,12.))); }
float segment(vec2 p,vec2 a,vec2 b) {
    vec2 v=b-a;
    return length(p-a-v*sat(dot(p-a,v)/max(dot(v,v),1e-8)));
}
float weave(vec2 uv,float fp) {
    // Two intersecting yarn systems. Each arches above alternate crossings.
    vec2 g=uv+.105*vec2(noise(vec2(uv.y*.17,1.)),noise(vec2(uv.x*.17,6.)));
    vec2 cell=floor(g+.5), f=fract(g+.5)-.5;
    float parity=1.-2.*mod(cell.x+cell.y,2.);
    vec2 roundness=sqrt(max(vec2(0.),1.-(f*f)/(.515*.515)));
    vec2 z=roundness*.56+parity*vec2(cos(PI*f.y),-cos(PI*f.x))*.21;
    float warp=smoothstep(-.075,.075,z.x-z.y);
    float arc=mix(roundness.y,roundness.x,warp);
    float face=mix(f.y,-f.x,warp);
    float thread=mix(g.x+f.y*.87,g.y-f.x*.87,warp);
    float twist=band(thread*15.,fp*15.);
    float contact=1.-.26*exp(-abs(z.x-z.y)*9.);
    float value=(.62+.36*arc+.24*face+.063*twist)*contact;
    return mix(value,.88,smoothstep(.30,1.15,fp));
}

// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
vec3 film(vec3 x){return sqrt(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.));}
float bell(float x){return exp(-x*x);}
// Integrate length along the pocket mouth, in wale pitches.
float run(float x){
    float s=0.;
    for(int k=0;k<16;k++){
        float u=x*(float(k)+.5)/16.;
        s+=sqrt(1.+sq(-.24+.2576*sin(.46*u)+.078*cos(1.3*u)));
    }
    return x*s/16.;
}
vec3 lockstitch(vec3 cloth,vec2 p,vec3 L,float fp,float dl){
    float id=floor(p.x);
    float f=fract(p.x);
    float r=hash(vec2(id,78.));
    float z=mix(r,hash(vec2(id+1.,78.)),smoothstep(0.,1.,f));
    float y=p.y+.036*(z-.5)+.009*sin(p.x*7.);
    float end=min(f,1.-f);
    float hole=length(vec2(end,y*1.13));
    cloth*=1.-.83*bell(hole/.092);
    cloth*=1.-.42*bell((y-.024)/.057)*smoothstep(.0,.09,end);
    float radius=.044*(.98+.12*(r-.5))*smoothstep(.005,.09,end);
    float v=clamp(y/max(radius,.01),-1.,1.);
    float wrap=asin(v);
    float theta=3.*wrap+TAU*(f*10.+r);
    float ply=band(theta,fp*94.);
    float fuzz=band(theta*4.+6.*r,fp*353.);
    float alpha=aa(abs(y)-radius*(.955+.07*ply),fp)*smoothstep(.012,.045,end);
    float lean=2.2*sign(f-.5)*bell(end/.084);
    vec3 N=normalize(vec3(turn(atan(dl))*vec2(lean+.17*ply,-v+.2*ply),cos(wrap)+.14));
    float light=max(0.,dot(N,L));
    float shine=bell((dot(N,normalize(L+vec3(0,0,1)))-1.)/.13);
    vec3 yarn=vec3(.57,.326,.124)*(.26+.62*light+.19*shine)*(.88+.21*ply+.11*fuzz);
    return mix(cloth,yarn*(.09+.91*smoothstep(.02,.14,end)),alpha);
}
// Tapered cut ends. Evaluate each root in material space, including neighbours.
vec2 nap(vec2 uv,float fp,vec3 L,float density){
    vec2 g=uv*density;
    float value=0., coverage=0.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 k=floor(g)+vec2(i,j);
        float r=hash(k+23.),b=hash(k-11.);
        vec2 root=k+vec2(hash(k),hash(k+9.));
        float s=fract(root.x/density+.5)-.5;
        vec2 dir=normalize(vec2(s*2.4+r*1.47-.735,.36+.7*b));
        vec2 v=g-root;
        float len=.57+.26*hash(k+38.);
        float t=clamp(dot(dir,v)/len,0.,1.);
        float dist=length(v-t*len*dir+vec2(-dir.y,dir.x)*(t*(1.-t)*(r-.5)*.62));
        float w=fp*density;
        float a=aa(dist-(density<10.?.045:.105)*(1.-.58*t),w)*min(1.,.21/w);
        float sheen=bell((dot(dir,L.xy)+.34)/.44);
        float tip=.43+1.3*b+.94*sheen;
        float rooted=1.-smoothstep(.42,.474,abs(s));
        value+=a*mix(-.31,tip*.68,t)*rooted;
        coverage+=a*rooted;
    }
    return vec2(value,coverage);
}
vec3 render(vec2 p,float fp,vec3 L){
    float x=p.x;
    float lip=-1.05-.24*x-.56*cos(.46*x)+.06*sin(1.3*x);
    float dl=-.24+.2576*sin(.46*x)+.078*cos(1.3*x);
    float depth=(lip-p.y)*inversesqrt(1.+dl*dl);
    float edgeU=cos(.31)*x+sin(.31)*lip+.15*sin(.76*x);
    float edge=.071*sq(sin(PI*(edgeU+.065)))+.018*(noise(vec2(x*31.,6.))-.5)+.013*(noise(vec2(x*102.,2.))-.5);
    float d=depth-edge;
    float press=bell((depth-.52)/.16)+bell((depth-1.31)/.16);
    float strain=.33*((depth-.52)/.16*bell((depth-.52)/.16)+(depth-1.31)/.16*bell((depth-1.31)/.16));
    bool front=d>0.;
    float a=x+.44*p.y+.24*sin(.69*p.y);
    float b=x-.3*p.y;
    float slope=-1.38*a*bell(a*.52)+.56*(b-4.)*bell((b-4.)*.67);
    vec2 uv=p;
    uv.x+=.24*tanh(.78*a)+.14*tanh(.9*(b-4.))+.16*sin(.85*p.y+.21*x);
    uv.y+=.08*sin(.66*x);
    if(front){
        uv=turn(-.31)*vec2(x+.15*sin(.76*x+.6*depth),p.y+.26*exp(-depth*6.));
        uv.y+=.031*sin(3.*x)*press;
        slope=.51*sin(.87*x-depth*.72)+.31*slope;
    }
    uv.x+=.024*(noise(uv*vec2(1.7,2.9))-.5);
    float id=floor(uv.x+.5),q=uv.x-id;
    vec2 groom=vec2(q,uv.y-abs(q)*.55);
    float tuft=.42*noise(uv*vec2(7,12))+.33*noise(groom*vec2(31,46)+id)+.25*noise(uv*93.);
    vec2 hair=nap(uv,fp,L,19.)+nap(uv+.01,fp,L,38.);
    vec2 whisker=nap(uv,fp,L,8.);
    float w=.449+.045*(noise(vec2(id,uv.y*2.7))-.5)+.033*(tuft-.5)+.023*(noise(uv*66.)-.5)+.018*(front?press:0.);
    float side=clamp(q/w,-1.,1.);
    float h=sqrt(max(0.,1.-side*side));
    float roll=front?3.5*exp(-11.*d)-.33*bell((d-.32)*5.)+strain:0.;
    vec3 N=normalize(vec3(turn(front?.31:0.)*vec2(side,.18*(tuft-.5))+vec2(-slope-dl*roll,roll),.23+h));
    float ao=.23+.77*sqrt(h);
    // A nearby softbox rakes the cloth from side to side.
    float broad=dot(normalize(vec3(-slope,-.32*slope,1)),L);
    float shade=.44+.62*smoothstep(-.4,.82,broad);
    float key=max(0.,dot(L,N))*shade;
    vec3 T=normalize(vec3(turn(front?.31:0.)*vec2(side,.56+.52*(tuft-.5)),.45*h));
    float sheen=bell(dot(T,normalize(L+vec3(0,0,1)))/.35);
    key+=.23*sheen*shade*(.4+.6*h);
    float occ=front?1.-.42*press:1.-.94*exp(d*(2.1+.7*sin(x)+.65*(L.y-L.x*dl)));
    float pile=aa(abs(q)-w,fp);
    float ground=weave(uv*vec2(12.,14.),fp*14.);
    float wear=.32*noise(uv*vec2(.53,.28))+.17*noise(uv*vec2(2.2,1.1))+(front?.34*exp(-d*2.):0.);
    vec3 dye=mix(vec3(.29,.089,.035),vec3(.51,.272,.128),wear)*(.71+.5*tuft+.13*hash(vec2(id,2.)));
    vec3 c=dye*occ*mix((.085+.18*max(0.,broad))*ground,ao*(.103+.065*shade+1.05*key),pile);
    c*=max(.25,1.+hair.x*.96+.94*(tuft-.5));
    c+=occ*dye*(.38*hair.y+.41*whisker.y)*(1.-pile);
    c*=1.+.54*whisker.x;
    // Pile reflects the long source along the brushed flanks.
    c+=vec3(.064,.042,.028)*pile*occ*sheen*shade*(1.-h)*(.38+tuft+hair.y);
    if(front){
        for(int i=0;i<2;i++){
            vec2 s=vec2(run(x)+.19*float(i)+.38,depth-.52-.79*float(i));
            c=lockstitch(c,s,L,fp,dl);
        }
    }
    float beam=bell((x+L.x*4.5-.38*p.y)/6.8);
    return film(c*(.65+.62*beam)*vec3(1.,1.01,1.1));
}
void main(){
    float t=TAU*fract(uTime/3.);
    vec3 L=normalize(vec3(.98*cos(t),.48+.45*sin(t),.69));
    if(uLightMode==2)L=normalize(vec3(-1.,.12,.16));
    if(uLightMode==3)L=normalize(vec3(.16,1.,.23));
    float fp=pixel()*(uCamMode==1?2.65:6.65);
    vec2 p=fp*(gl_FragCoord.xy-.5*uResolution)+(uCamMode==1?vec2(.55,-1.75):vec2(0));
    vec3 c=vec3(0);
    for(int i=0;i<2;i++)c+=.5*render(p+fp*vec2(.23,.19)*(float(i)*2.-1.),fp,L);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
