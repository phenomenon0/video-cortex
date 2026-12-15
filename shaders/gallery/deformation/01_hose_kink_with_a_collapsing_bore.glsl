#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-deformation-lib-01-hose-kink-with-a-collapsing-bore
// Hose kink with a collapsing bore
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;
const float PI=3.14159265;
// ACES fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform int uCamMode;
uniform int uLightMode;
uniform float uOpen;
float R,A,load,px;
float sq(float x){return x*x;}
float hash(vec2 p){
    uvec2 k=uvec2(ivec2(p));
    uint v=(k.x*2246822519u)^(k.y*3266489917u);
    v=(v^(v>>13u))*2246822519u;
    return float(v>>8u)/16777216.;
}
float grain(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y)-.5;
}
// Inverse sweep. Arc length and both straight lengths remain constant.
vec3 section(vec3 p){
    vec2 v=vec2(abs(p.x),R-p.z);
    float a=min(A,atan(v.x+1.e-8,v.y));
    vec2 n=vec2(sin(a),cos(a));
    float s=a*R+max(0.,dot(v,vec2(n.y,-n.x)));
    return vec3(sign(p.x)*s,dot(v,n)-R,p.y-.232);
}
// Stadium perimeter 2*pi*r + 4*h. Both plies follow parallel offsets.
vec4 profile(vec3 q){
    float s=q.x;
    float k=load*exp(-sq(s/.248));
    float h=.167*k;
    float y=q.z-.570796*h;
    float x=q.y-.092*k;
    float wrinkle=(.015*exp(-sq((abs(s)-.216)/.042))-.009*exp(-sq((abs(s)-.295)/.054)))
                 *load*smoothstep(.0,.09,-x);
    x+=wrinkle;
    float z=y-clamp(y,-1.570796*h,1.570796*h);
    return vec4(length(vec2(x,z))-.232+h,x,y,h);
}
vec3 field(vec3 p){
    vec3 q=section(p);
    vec4 f=profile(q);
    float wall=abs(f.x+.024)-.024;
    float cap=max(-1.44-q.x,q.x-1.22);
    float cut=min(f.z-.012+.06*f.w-uOpen*.42,.622-abs(q.x));
    float edge=max(cut,cap);
    vec2 b=vec2(wall,edge)+.003;
    float d=min(max(b.x,b.y),0.)+length(max(b,0.))-.003;
    return vec3(d,f.x,edge);
}
float dist(vec3 p){return field(p).x;}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);float e=.00048;
    return normalize(k.xyy*dist(p+e*k.xyy)+k.yyx*dist(p+e*k.yyx)+
                     k.yxy*dist(p+e*k.yxy)+k.xxx*dist(p+e*k.xxx));
}
float shadow(vec3 p,vec3 l){
    float v=1.,t=.009;
    for(int j=0;j<54;j++){
        float d=dist(p+l*t);
        v=min(v,4.2*d/t);
        if(v<.015||p.y+l.y*t>.68)break;
        t+=clamp(.69*d,.005,.14);
    }
    return smoothstep(.0,1.,v);
}
vec3 shade(vec3 p,vec3 rd,bool floorHit){
    vec3 l=normalize(vec3(-.52,1.,.18)-p*.23);
    if(uLightMode==2)l=normalize(vec3(.93,.34,.25));
    if(uLightMode==3)l=normalize(vec3(.32,.55,-1.));
    vec3 n=floorHit?vec3(0,1,0):normalAt(p);
    float sh=shadow(p+n*.003,l);
    float ao=1.;
    for(int i=1;i<=4;i++){
        float t=.017*float(i*i);
        ao-=.19*clamp(1.-min(p.y+n.y*t,dist(p+n*t))/t,0.,1.);
    }
    if(floorHit){
        vec2 uv=p.xz;
        float patina=.18*grain(uv*6.)+.09*grain(uv*39.)+.13*grain(uv*310.);
        float pool=exp(-.79*dot(uv-vec2(-.36,.17),uv-vec2(-.36,.17)));
        return vec3(.054,.079,.093)*(.42+.82*pool+patina)*ao*ao*(.38+.62*sh);
    }
    vec3 q=section(p);
    vec4 f=profile(q);
    float s=q.x;
    // Unroll each quadrant by its developed length to anchor the print.
    float side=1.570796*f.w;
    float arc=min(side,abs(f.z))+(.232-f.w)*atan(max(0.,abs(f.z)-side),abs(f.y)+1.e-8);
    float a=sign(f.z)*(f.y<0.?PI-arc/.232:arc/.232);
    vec2 uv=vec2(s,a*.232);
    float speck=grain(uv*342.);
    float drag=grain(uv*vec2(22,184));
    float mottled=grain(uv*21.);
    float face=smoothstep(-.002,.002,field(p).z-abs(f.x+.024)+.024);
    float liner=1.-smoothstep(-.027,-.025,f.x);
    vec3 rubber=vec3(.317,.031,.012);
    float stripe=1.-smoothstep(.009,.009+px,abs(abs(uv.y-.321)-.023));
    rubber=mix(rubber,vec3(.65,.40,.14),stripe*(.84+.29*speck+.16*drag));
    vec3 base=mix(rubber,vec3(.026,.031,.036),liner);
    // Two staggered braids are sheared by the section plane.
    float along=abs(s)>.95?uv.y:s;
    float depth=f.x+.023;
    float pitch=abs(s)>.95?.0140163:.017;
    float tow=mod(along+depth*.66+.001*speck,pitch)-.5*pitch;
    float other=mod(along-depth*.66+.5*pitch+.001*drag,pitch)-.5*pitch;
    float bundle=min(length(vec2(depth+.004,tow*.54)),length(vec2(depth-.004,other*.54)));
    float thread=1.-smoothstep(.002,.0034+px*.72,bundle);
    vec3 yarn=vec3(.54,.32,.125)*(.83+.57*speck+.32*drag+.19*sin(1230.*along));
    base=mix(base,yarn,thread*face);
    base*=1.+.13*mottled+.12*drag+.28*speck;
    float weave=sin(243.*uv.x+45.*a)*sin(243.*uv.x-45.*a);
    vec3 tangent=vec3(cos(clamp(s/R,-A,A)),0,sin(clamp(s/R,-A,A)));
    n=normalize(n+((.077-.066*liner)*weave+.069*speck)*tangent+.09*drag*cross(n,tangent));
    float nl=max(dot(n,l),0.);
    vec3 r=reflect(rd,n);
    float key=pow(max(dot(r,l),0.),13.);
    float strip=exp(-sq((r.x-.45)/.29))*smoothstep(-.1,.65,r.y);
    float rim=pow(max(dot(r,normalize(vec3(.48,.65,-.81))),0.),9.);
    float fres=.035+.38*pow(clamp(1.+dot(rd,n),0.,1.),4.);
    vec3 spec=vec3(1,.91,.79)*key*sh*2.3+vec3(.68,.84,1.)*(strip+2.*rim);
    vec3 fill=vec3(.22,.26,.31)*(.68+.32*n.y);
    float bounce=max(dot(n,normalize(vec3(.06,.18,1.))),0.);
    fill+=vec3(.47,.43,.39)*bounce*(.23+.77*face);
    return ao*ao*(base*(fill+1.09*nl*sh)+spec*fres*(1.-.63*face)*(1.+.34*drag+.21*speck))+.001;
}
vec3 render(vec2 offset){
    vec3 target=vec3(-.094,.21,.396);
    vec3 eye=vec3(.52,3.65,2.58);
    float focal=3.76;
    if(uCamMode==1){target=vec3(0,.251,.079);eye=vec3(-.29,2.39,.91);focal=4.26;}
    vec3 fw=normalize(target-eye),rt=normalize(cross(fw,vec3(0,1,0)));
    vec2 uv=(2.*(gl_FragCoord.xy+offset)-uResolution)/min(uResolution.y,uResolution.x*.75);
    vec3 rd=normalize(focal*fw+uv.x*rt+uv.y*cross(rt,fw));
    float end=-eye.y/rd.y,t=(.68-eye.y)/rd.y;
    bool hit=false;
    for(int i=0;i<180;i++){
        float d=dist(eye+t*rd);
        if(d<.00022){hit=true;break;}
        t+=.46*d;
        if(t>end)break;
    }
    return shade(eye+(hit?t:end)*rd,rd,!hit);
}
void main(){
    float bend=.5-.5*cos(2.*PI*fract(uTime/3.));
    A=.758+.446*bend;
    R=.435/A;
    load=.07+.93*smoothstep(.12,.995,bend);
    px=(uCamMode==1?1.1:2.4)/uResolution.y;
    vec3 c=.5*(render(vec2(-.22,.21))+render(vec2(.22,-.21)));
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(clamp(c,0.,1.),vec3(.454545)),1.);
}
