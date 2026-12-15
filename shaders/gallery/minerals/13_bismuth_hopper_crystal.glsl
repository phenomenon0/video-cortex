#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-13-bismuth-hopper-crystal
// Bismuth hopper crystal
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;

float hash2(vec2 cell) {
    uvec2 v = uvec2(ivec2(floor(cell)));
    uint n = (v.x * 1597334677u) ^ (v.y * 3812015801u);
    n = (n ^ (n >> 16u)) * 2246822519u;
    return float(n ^ (n >> 13u)) / 4294967296.;
}

float noise2(vec2 p) {
    vec2 cell = floor(p), f = fract(p);
    f = f*f*(3.-2.*f);
    return mix(mix(hash2(cell),hash2(cell+vec2(1,0)),f.x),
               mix(hash2(cell+vec2(0,1)),hash2(cell+1.),f.x), f.y);
}

float cloud(vec2 p) {
    return .52*noise2(p)+.27*noise2(p*2.13+5.)+.14*noise2(p*4.37-9.)+.07*noise2(p*9.17);
}

uniform int uCamMode;
uniform int uLightMode;
uniform float uOpen;
const float floorY=-.62;
struct Hit {float t; vec3 n,p,edge; float id,k,lip,band;};
float mx(vec3 a){return max(a.x,max(a.y,a.z));}
float mn(vec3 a){return min(a.x,min(a.y,a.z));}
vec3 axis(vec3 a,float b){return vec3(equal(a,vec3(b)));}
void crystal(vec3 origin,vec3 dir,vec3 mouth,float w,vec3 y,float angle,float aspect,float id,int count,float split,inout Hit hit){
    y=normalize(y);
    vec3 x=normalize(cross(y,vec3(0,0,1))),z=cross(x,y);
    mat3 B=mat3(x*cos(angle)+z*sin(angle),y,z*cos(angle)-x*sin(angle));
    vec3 o=transpose(B)*(origin-mouth)/w,d=transpose(B)*dir;
    vec3 inv=1./mix(d,vec3(.000001),lessThan(abs(d),vec3(.000001)));
    vec3 bound=vec3(aspect+.01,.56,1.01);
    vec3 b=(vec3(0,-.55,0)-o)*inv,r=abs(inv)*bound;
    if(mx(b-r)>min(hit.t/w,mn(b+r))||mn(b+r)<0.)return;
    float top=0.;
    for(int i=0;i<14;i++){
        if(i>=count)break;
        float k=float(i),f=k/float(count-1);
        float bottom=-(k+1.+.58*(hash2(vec2(k,id))-.5))/float(count);
        vec2 size=vec2(aspect,1.)*(1.-(count<8?.22:.46)*f+.034*f*sin(vec2(2.3,4.)*k+id));
        vec2 drift=f*vec2(.13,-.09);
        vec3 c=vec3(drift.x,(top+bottom)*.5,drift.y);
        vec3 ext=vec3(size.x,(top-bottom)*.501,size.y);
        top=bottom;
        vec3 bc=(c-o)*inv,br=ext*abs(inv);
        float a=mx(bc-br),end=mn(bc+br);
        if(a>=end||a*w>=hit.t||end<.0001)continue;
        vec3 n=-sign(inv)*axis(bc-br,a);
        float inner=.868*(1.-f)+.021*sin(k*2.8+id);
        vec2 center=drift+vec2(.093,-.119)*f;
        vec2 hole=vec2(aspect,1.)*inner;
        vec2 notch=size+drift-vec2(split,split*.78)*max(0.,1.-2.3*f)+.052*sin(k*2.1+vec2(1,3));
        vec3 face=c,rad=ext;
        // Subtract the union of the recessed well and an unfinished corner.
        for(int j=0;j<3;j++){
            bool well=j==1;
            if(well&&i==count-1)continue;
            if(!well&&(split==0.||f>=.435))continue;
            vec2 ctr=well?center:notch+2.,sz=well?hole:vec2(2.);
            vec2 m=(ctr-o.xz)*inv.xz,s=sz*abs(inv.xz);
            float enter=max(m.x-s.x,m.y-s.y),leave=min(m.x+s.x,m.y+s.y);
            if(a>=enter-.000001&&a<leave){
                a=leave;n=m.x+s.x<m.y+s.y?vec3(-sign(inv.x),0,0):vec3(0,0,-sign(inv.z));
                face.xz=ctr;rad.xz=sz;
            }
        }
        if(a*w<.00008||a>=end||a*w>=hit.t)continue;
        vec3 p=o+d*a;
        vec3 gap=abs(abs(p-face)-rad)+abs(n)*5.;
        float lip=mn(gap);
        vec3 side=axis(gap,lip)*sign(p-face);
        float band=p.y;
        if(abs(n.y)>.5){
            vec2 offset=p.xz-center;
            vec2 v=abs(offset)-hole;
            band=max(v.x,v.y);
            if(i<count-1&&length(max(v,0.))<lip){
                lip=length(max(v,0.));
                side=v.x>v.y?vec3(-sign(offset.x),0,0):vec3(0,0,-sign(offset.y));
            }
        }
        hit=Hit(a*w,B*n,p,B*side,id,f,lip*w,band*w);
    }
}
Hit trace(vec3 o,vec3 d){
    Hit h=Hit(50.,vec3(0),vec3(0),vec3(0),0.,0.,0.,0.);
    crystal(o,d,vec3(-.13,.44,-.103),.625,vec3(.12,1,.24),-.065,1.10,1.,13,.89,h);
    crystal(o,d,vec3(-.738,-.14,.134),.347,vec3(-.56,1,.36),-.21,.89,2.,8,0.,h);
    crystal(o,d,vec3(.722,-.094,-.038),.421,vec3(.49,1,.14),-.13,.77,3.,9,.34,h);
    crystal(o,d,vec3(-.067,-.237,.563),.339,vec3(.16,1,.45),-.11,1.13,4.,8,.0,h);
    crystal(o,d,vec3(-.12,-.19,-.08),.53,vec3(0,1,0),-.19,1.19,5.,8,0.,h);
    crystal(o,d,vec3(.353,-.094,.536),.218,vec3(.24,1,.36),-.08,.97,6.,7,.0,h);
    crystal(o,d,vec3(.657,.181,-.286),.252,vec3(.13,1,.24),-.066,.84,7.,7,.57,h);
    crystal(o,d,vec3(-.39,-.101,.607),.15,vec3(.12,1,.24),-.066,.82,8.,5,0.,h);
    crystal(o,d,vec3(.374,-.393,.594),.139,vec3(.26,1,.51),-.09,1.08,9.,5,0.,h);
    return h;
}
vec3 oxide(float thick,float cosine){
    float path=12.56637*2.32*thick*sqrt(.8142+.1858*cosine*cosine);
    vec3 film=vec3(0),weight=film;
    for(int i=0;i<14;i++){
        float nm=403.+23.*float(i);
        vec3 v=(nm-vec3(615,537,452))/vec3(36,28,23);
        vec3 s=exp(-.5*v*v);
        film+=s*(.5+.5*cos(path/nm+.37));weight+=s;
    }
    return .033+.76*pow(max(film/weight,vec3(0)),vec3(1.48));
}
float sq(float x){return x*x;}
vec3 studio(vec3 r,vec3 p){
    vec3 v=normalize(r+.51*p);
    float a=uLightMode==2?.63:uLightMode==3?-1.4:0.;
    v.xz=mat2(cos(a),sin(a),-sin(a),cos(a))*v.xz;
    float panel=exp(-sq((v.x+.54)/.28))*smoothstep(.01,.47,v.y);
    float rim=exp(-sq((v.z-.22)/.106))*smoothstep(-.65,.3,v.x);
    float strip=exp(-sq((v.y+.43)/.11))*smoothstep(-1.,.2,v.z);
    return vec3(.032,.04,.059)+.22*smoothstep(-.3,.7,v.y)+
        vec3(1.7,1.53,1.34)*panel+vec3(1.15,1.43,1.8)*rim+vec3(.56,.48,.47)*strip;
}
vec3 render(vec2 uv){
    float phase=6.2831853*fract(uTime/3.);
    float az=.61+.266*sin(phase),el=.595+.082*cos(phase);
    vec3 v=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    vec3 x=normalize(cross(vec3(0,1,0),v)),y=cross(v,x);
    vec3 aim=uCamMode==1?vec3(.025,.30,.07):vec3(0,.021,0);
    vec3 o=aim+5.*v,d=normalize((uv.x*x+uv.y*y)*(uCamMode==1?.455:1.165)-5.*v);
    Hit h=trace(o,d);
    vec3 light=normalize(uLightMode==2?vec3(-1,.21,.1):uLightMode==3?vec3(.3,.7,-1):vec3(-.7,1,.37));
    float floorT=(floorY-o.y)/d.y;
    if(h.t>=floorT){
        vec3 p=o+floorT*d;
        float ao=smoothstep(.18,1.02,length(p.xz*vec2(.91,1.16)));
        float pool=exp(-.59*dot(p.xz+vec2(.75,.62),p.xz+vec2(.75,.62)));
        float vis=0.;
        for(int j=0;j<6;j++){
            float a=float(j)*2.4+hash2(gl_FragCoord.xy)*6.28;
            vec3 l=normalize(light+.28*vec3(cos(a),0,sin(a))*sqrt((float(j)+.5)/6.));
            vis+=trace(p,l).t>40.?1./6.:0.;
        }
        return vec3(.033,.035,.043)*(.36+pool)*(.73+.46*cloud(p.xz*6.)+.13*noise2(p.xz*271.))*(.29+.71*vis)*(.21+.79*ao);
    }
    vec3 p=o+d*h.t;
    float visible=trace(p+.00025*h.n,light).t>40.?1.:0.;
    vec2 st=h.p.xz+vec2(.37,.82)*h.p.y+h.id;
    float textureA=cloud(st*3.3);
    float ridge=noise2(vec2(h.band*152.,dot(st,vec2(3,5))))-.5;
    float grain=noise2(st*113.)-.5;
    float lip=1.-smoothstep(.0001,.0038,h.lip);
    vec3 n=normalize(h.n+h.edge*.59*lip+vec3(.56,.89,.28)*(.068*ridge+.032*grain+.12*(textureA-.5)));
    // Cooling varies across the aggregate. Smaller steps trap a finer oxide pattern.
    float fine=noise2(vec2(h.band*387.,dot(st,vec2(11,17))))-.5;
    float patches=cloud(st*14.2+textureA*2.);
    float cooling=cloud(p.xz*2.2+p.y*1.35);
    float thickness=164.+39.*p.x-44.*p.z+28.*h.k+54.*(cooling-.5)
                   +29.*(textureA-.5)+16.*(patches-.5)+4.*ridge+11.*sin(h.id*3.+floor(h.k*4.)*.75);
    vec3 tint=oxide(thickness,dot(d,n));
    tint=mix(tint,vec3(.78,.71,.62),clamp(.55*lip+.39*smoothstep(.56,.76,.51*patches+.49*textureA)+.05,0.,.93));
    vec3 r=reflect(d,normalize(n+.016*fine*vec3(1,.72,.61)));
    Hit bounce=trace(p+.0003*h.n,r);
    vec3 env=studio(r,p);
    if(bounce.t<40.){
        vec3 other=oxide(171.+53.*bounce.p.x-42.*bounce.p.z+32.*bounce.k,dot(r,bounce.n));
        env=mix(env,.027+(.21+other)*(.09+.47*studio(reflect(r,bounce.n),p+r*bounce.t)),.78);
    }
    float key=max(0.,dot(light,n))*visible;
    float ao=(1.-.73*h.k)*smoothstep(floorY-.08,floorY+.49,p.y);
    return vec3(.006)+ao*(tint*(env*(.38+.62*visible)+.08*key+.035)*(.87+.65*ridge+.27*grain+.65*fine+.48*patches)+lip*(.069+.235*key));
}
// ACES fit by Krzysztof Narkowicz.
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/min(uResolution.y,.78*uResolution.x);
    vec2 j=vec2(.49,.26)/uResolution.y;
    vec3 c=.5*(render(uv+j)+render(uv-j));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
