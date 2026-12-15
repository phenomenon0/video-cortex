#version 300 es
// Misregistered colour separations
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-print-lib-06-misregistered-colour-separations
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uOpen;
uniform float uTime;
uniform int uCamMode, uLightMode;
out vec4 fragColor;

float hashCell(ivec2 p) {
    uint h = uint(p.x)*2246822519u + uint(p.y)*3266489917u + 1597334677u;
    h ^= h >> 16u;
    h *= 2246822519u;
    return float(h ^ (h >> 13u)) / 4294967295.;
}

float noise2(vec2 p) {
    ivec2 i=ivec2(floor(p));
    vec2 f=fract(p);
    f *= f*(3.-2.*f);
    return mix(mix(hashCell(i),hashCell(i+ivec2(1,0)),f.x),
               mix(hashCell(i+ivec2(0,1)),hashCell(i+ivec2(1)),f.x),f.y);
}

float cloud(vec2 p) {
    float n=0., weight=.53;
    for(int i=0;i<5;i++) {
        n+=weight*noise2(p);
        p=mat2(1.67,1.21,-1.21,1.67)*p+vec2(5.1,7.6);
        weight*=.48;
    }
    return n;
}

float inside(float d) {
    float w=max(.0001,.65*fwidth(d));
    return 1.-smoothstep(-w,w,d);
}

vec2 coord() {
    return (gl_FragCoord.xy-.5*uResolution)/min(uResolution.x,uResolution.y);
}

mat2 rotate(float a) {
    return mat2(cos(a),sin(a),-sin(a),cos(a));
}

float pulpHeight(vec2 p) {
    vec2 warp=vec2(noise2(p*45.),noise2(p*43.+4.))*.007;
    vec2 q=rotate(.51)*(p+warp);
    float pits=noise2(q*vec2(148.,213.));
    float hills=cloud((p+warp)*63.);
    return .49*hills+.31*pits+.20*noise2(q*vec2(326.,558.));
}

float strands(vec2 p) {
    vec2 q=p*112.;
    ivec2 cell=ivec2(floor(q));
    float fiber=0.;
    for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++){
        ivec2 id=cell+ivec2(x,y);
        vec2 v=q-vec2(id)-vec2(hashCell(id),hashCell(id+19));
        float angle=6.28*hashCell(id+53);
        vec2 local=rotate(angle)*v;
        local.y+=.16*local.x*local.x;
        float d=length(vec2(max(abs(local.x)-.46,0.),local.y));
        fiber=max(fiber,(1.-smoothstep(.018,.083,d))*(.2+.8*hashCell(id+73)));
    }
    return fiber;
}

vec3 stock(vec2 p,vec3 base,float roughness) {
    float h=pulpHeight(p), f=strands(p);
    float relief=h+.048*f;
    vec2 slope=vec2(dFdx(relief),dFdy(relief))*min(uResolution.x,uResolution.y)*.0031;
    vec3 n=normalize(vec3(-slope*roughness,1.));
    float light=dot(n,normalize(vec3(-.72,.55,.83)));
    return base*(.64+.50*light)+.075*(h-.46)+.021*f;
}

vec3 board(vec2 p) {
    vec2 g=rotate(-.07)*p;
    float grain=cloud(g*vec2(3.5,45.));
    float annual=.5+.5*sin(g.y*215.+12.*grain);
    return mix(vec3(.234,.179,.135),vec3(.374,.287,.212),.66*grain+.34*annual)
           +.03*(noise2(g*vec2(30.,640.))-.5);
}

const float TAU=6.283185307;
float px;
float mask(float d){return 1.-smoothstep(-px*.65,px*.65,d);}
float line(vec2 p,vec2 a,vec2 b){
    vec2 v=b-a;
    return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.,1.));
}
// Spot colour densities in yellow, magenta, cyan order.
vec3 sprig(vec2 p){
    float stem=min(line(p,vec2(.087,.009),vec2(.273,.16)),
                   line(p,vec2(.178,.083),vec2(.264,.012)));
    vec3 ink=vec3(.98,.58,.86)*mask(stem-.004);
    for(int j=0;j<2;j++){
        bool top=j==0;
        vec2 l=rotate(top?-.53:.59)*(p-(top?vec2(.219,.115):vec2(.231,.039)));
        float len=top?.275:.286;
        float t=clamp(l.x/len,0.,1.);
        float arch=sin(3.141593*t);
        float y=l.y-arch*(top?.019:.029)+.004*sin(TAU*t);
        float s=sign(y);
        float w=(top?.085:.073)*arch*(1.12-.24*t+.038*sin(t*16.+s));
        float v=abs(y)/max(w,.002);
        float k=8.*t-4.7*abs(y)-.92*v*v+.18*s+.11*sin(14.*t);
        float vein=abs(fract(k)-.5)*.034;
        float d=max(abs(y)-w+.0009*sin(k*22.),max(-l.x,l.x-len));
        float rib=mask(abs(y)-.0026*(1.-t)-.0004);
        float fine=mask(vein-.0019*(1.-.74*v))*(1.-smoothstep(.73,1.,v));
        float shade=.5+.17*s+.09*cos(k*TAU)+.24*v-.2*t;
        vec3 leaf=mix(vec3(.58,.0,.55),vec3(.95,.42,1.),clamp(shade,0.,1.));
        leaf=mix(leaf,vec3(.77,.02,.08),max(rib,.76*fine));
        ink=mix(ink,leaf,mask(d));
    }
    return ink;
}
vec3 citrus(vec2 p,vec3 under){
    vec2 q=rotate(.21)*(p+vec2(.102,-.025))/vec2(1.02,.98);
    float a=atan(q.y,q.x+1e-8), r=length(q);
    float b=a+.042*sin(3.*a+.9)+.021*sin(5.*a)+.012*sin(7.*a+17.*r);
    float sector=floor(b*11./TAU+.5);
    float axis=sector*TAU/11.;
    float id=cos(axis*4.+.8);
    float edge=r*(1.+.026*sin(3.*a)+.012*cos(5.*a)+.008*sin(9.*a))+.003*(noise2(q*87.)-.5);
    float side=r*sin(TAU/22.-abs(b-axis))-.005;
    float end=edge-.255-.004*id;
    float corner=.016;
    float flesh=length(max(vec2(end,-side)+corner,0.))-corner;
    flesh=max(flesh,.019+.007*sin(11.*b+1.4)+.005*id-r);
    vec2 local=rotate(-axis)*q;
    // Juice vesicles run lengthwise with the wedge.
    vec2 cell=local*vec2(23.,78.);
    cell.y+=.44*sin(local.x*30.+axis)+.64*noise2(local*42.);
    float best=4.,lobe=0.,glint=0.;
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        ivec2 h=ivec2(floor(cell))+ivec2(x,y);
        vec2 f=cell-vec2(h)-.22-.56*vec2(hashCell(h),hashCell(h+41));
        float d=dot(f,f);
        if(d<best){
            best=d;lobe=hashCell(h+17);
            glint=mask((length((f+vec2(.06,.18))*vec2(.51,1.))-.155)*.013);
        }
    }
    float ruby=clamp(.56+.23*id+.28*(lobe-.5)+.28*sin(a*2.+r*15.)+.24*best,0.,1.);
    vec3 pulp=mix(vec3(.96,.38,0.),vec3(.82,.97,.049),ruby);
    pulp*=1.-.84*glint*smoothstep(.34,.8,lobe);
    float pore=noise2(q*187.);
    vec3 peel=mix(vec3(.99,.42,.0),vec3(.94,.91,.27),smoothstep(.27,.76,pore)*.56+.42*smoothstep(.288,.298,edge));
    vec3 ink=mix(vec3(.105,.01,0.),peel,mask(.276-edge+.006*(pore-.5)));
    ink=mix(ink,pulp,mask(flesh));
    vec2 seed=rotate(.16*id)*(local-vec2(.095+.027*id,.001));
    float stone=length(seed/vec2(.023,.009)*(vec2(1.,1.-seed.x*15.)))-1.;
    if(id>.66){
        ink=mix(ink,vec3(.86,.64,.35),mask(stone*.009-.0016));
        ink=mix(ink,vec3(.19,.055,.0),mask(stone*.009));
    }
    return mix(under,ink,mask(edge-.298));
}
float screenInk(vec2 p,float a,float tone){
    const float freq=131.;
    vec2 cell=abs(fract(rotate(a)*p*freq+.5)-.5);
    float t=min(tone,1.-tone);
    vec2 f=tone<.5?cell:.5-cell;
    float circle=length(f)-sqrt(t*.31831);
    float diamond=(f.x+f.y-sqrt(.5*t))*.7071;
    float d=mix(circle,diamond,smoothstep(.31,.5,t));
    float dotInk=mask(d/freq)*smoothstep(0.,.026,t);
    float screened=tone<.5?dotInk:1.-dotInk;
    return mix(tone,screened,.69*(1.-smoothstep(.0014,.0043,px)));
}
float plate(vec2 p,int i){
    vec2 k=abs(abs(p)-vec2(.487,.319));
    float mark=mask(min(abs(length(k)-.012)-.0011,min(k.x,k.y)-.001)*1.+max(0.,max(k.x,k.y)-.021));
    vec3 dye=citrus(p,sprig(p));
    // Three separate density wedges, each carried by its own plate.
    vec2 bar=p-vec2(.318,-.288);
    bar.x+=(1.-float(i))*.101;
    float strip=mask(max(abs(bar.y)-.010,abs(bar.x)-.034));
    float stepNo=clamp(floor((bar.x+.034)/.017),0.,3.);
    dye[i]=max(dye[i],strip*(.25+.25*stepNo));
    return max(mark,screenInk(p,.26+float(i)*.524,dye[i]));
}
void main(){
    px=max(1.31/uResolution.x,1./uResolution.y)*(uCamMode==1?.39:1.);
    vec2 w=(gl_FragCoord.xy-.5*uResolution)*px;
    vec2 p=rotate(.083)*w+(uCamMode==1?vec2(.128,.063):vec2(0));
    float edge=max(abs(p.x)-.562,abs(p.y)-.383)+.002*(noise2(p*207.)-.5);
    float shadow=max(abs(p.x-.004)-.562,abs(p.y+.008)-.383);
    vec3 base=board(w)*(.49+.51*smoothstep(-.006,.018,shadow))*(.78+.22*smoothstep(-.001,.005,edge));
    vec3 c=stock(p,vec3(.957,.925,.84),uLightMode==2?.83:.30);
    float cycle=TAU*fract(uTime/3.);
    float shift=(1.-clamp(uOpen,-1.,1.))*(.5-.5*cos(cycle));
    vec3 inks=vec3(plate(p-shift*vec2(-.008,.003),0),
                   plate(p-shift*vec2(.007,-.004),1),
                   plate(p-shift*vec2(.003,.006),2));
    float transfer=.96+.22*(noise2(p*401.)-.5)-.28*smoothstep(.56,.75,pulpHeight(p));
    c*=exp(-transfer*(inks.x*vec3(.025,.19,2.45)+inks.y*vec3(.085,2.31,1.18)+inks.z*vec3(2.86,.69,.46)));
    if(uLightMode==3)c*=vec3(1.025,1.01,.96)*(.95+.1*p.y);
    c*=1.-.09*dot(p,p)-.034*p.x+.045*p.y;
    c=mix(base,c,inside(edge));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
