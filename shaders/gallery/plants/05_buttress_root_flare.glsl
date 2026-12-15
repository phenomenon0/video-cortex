#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-05-buttress-root-flare
// Rainforest buttress | a continuous bole flaring into broad, load-bearing plank roots.
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
const float TAU=6.28318531;
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    mat2 turn=mat2(.8,.6,-.6,.8);
    return .55*noise2(p)+.27*noise2(turn*p*2.13+5.)
         +.13*noise2(p*4.57-9.)+.05*noise2(turn*p*9.12);
}
float sat(float x){return clamp(x,0.,1.);}
float n3(vec3 p){
    p=mat3(.36,.48,-.8,-.8,.6,0.,.48,.64,.6)*p;
    float z=floor(p.z),t=fract(p.z);
    vec2 u=p.xy+vec2(17,31)*mod(z,83.);
    return mix(noise2(u),noise2(p.xy+vec2(17,31)*mod(z+1.,83.)),t*t*(3.-2.*t));
}
float joinD(float a,float b,float k){
    float h=max(k-abs(a-b),0.);
    return min(a,b)-.25*h*h/k;
}
// A rib has a heavy foot, thin upper wall and a rounded dorsal edge.
// The toe continues down through the humus. Vary sweep independently of height.
float wing(vec2 q,float y,float a,float h,float span,float bow,float phase,float w){
    vec2 v=vec2(cos(a),sin(a));
    float r=dot(q,v),s=dot(q,vec2(-v.y,v.x));
    float x=max(0.,r-.22);
    s-=x*(bow*x+.087*sin(5.3*x+phase))+.028*sin(4.*y+phase+3.*x);
    float u=x/span;
    float top=h*exp(-2.56*u)-.17*u+(.05*sin(8.*x+phase)+.024*sin(14.*x+phase+y))*(1.-smoothstep(.44,.95,u));
    float thick=w*(.045+.075*exp(-2.*x)+.063*exp(-9.*y))*(1.-.45*sat(u));
    float side=abs(s)-thick;
    float end=(y-top)/sqrt(1.+6.55*top*top/(span*span));
    return -joinD(r-.055,joinD(-side,-end,thick*1.56),.075);
}
float wood(vec3 p){
    float y=max(p.y,-.09);
    vec2 q=p.xz-vec2(-.085+.046*y+.027*sin(3.8*y),.036*sin(y*3.));
    q+=.021*sin(q.yx*9.+vec2(2.,4.)*y);
    float r=length(q);
    float d=r-.275-.098*exp(-y*2.4);
    if(r>2.35)return r-2.17;
    d=joinD(d,wing(q,y,.32,2.08,1.41,-.11,1.,1.),.17);
    d=joinD(d,wing(q,y,1.11,2.48,.99,.28,3.,.94),.19);
    d=joinD(d,wing(q,y,2.36,1.68,1.09,.05,5.,.89),.16);
    d=joinD(d,wing(q,y,3.34,2.2,1.18,.18,2.,1.),.17);
    d=joinD(d,wing(q,y,4.32,1.33,1.44,-.12,2.,1.),.17);
    d=joinD(d,wing(q,y,5.46,2.51,1.05,-.16,4.,.92),.19);
    d=joinD(d,wing(q-vec2(.34,.041),y,.61,.46,.81,.11,4.,.63),.14);
    d=joinD(d,wing(q-vec2(-.29,.23),y,1.91,.43,.74,-.12,1.,.65),.125);
    return d+.034*(n3(p*vec3(9,4,9))-.5)+.009*(n3(p*vec3(27,9,27))-.5);
}
float soil(vec3 p){
    return p.y-.116*(noise2(p.xz*1.9)-.5)-.064*(noise2(p.xz*6.)-.5)-.025*(noise2(p.xz*19.)-.5);
}
float scene(vec3 p){return min(wood(p),soil(p));}
vec3 normalAt(vec3 p,float e){
    const vec2 k=vec2(1,-1);
    return normalize(k.xyy*scene(p+k.xyy*e)+k.yyx*scene(p+k.yyx*e)+k.yxy*scene(p+k.yxy*e)+k.xxx*scene(p+k.xxx*e));
}
float shade(vec3 p,vec3 l){
    float t=.016,v=1.;
    for(int j=0;j<32;j++){
        float d=wood(p+t*l);
        v=min(v,8.*d/t);
        if(d<.0003||t>2.7)break;
        t+=clamp(.8*d,.009,.24);
    }
    return smoothstep(0.,1.,v);
}
vec3 forest(vec3 ro,vec3 rd){
    vec3 c=vec3(.34,.48,.32);
    for(int i=0;i<4;i++){
        float j=float(i);
        vec2 p=ro.xy+rd.xy*((ro.z+14.-3.6*j)/(-rd.z));
        p.x+=.12*sin(j*43.)*p.y+.15*noise2(p*.7);
        p+=j*23.;
        float f=fbm(p*1.6),b=fbm(p*3.7);
        float cell=floor(p.x*.53);
        float trunk=abs(fract(p.x*.53)-.25-.5*hash(vec2(cell,j)))-.02-.118*hash(vec2(j+1.,cell));
        float mask=max(1.-smoothstep(-.038,.042,trunk),smoothstep(.43,.57,f+.33*b-.17));
        vec3 leaf=mix(vec3(.008,.028,.019),vec3(.24,.31,.068),smoothstep(.51,.84,b+.24*f));
        leaf=mix(leaf,vec3(.012,.018,.011)*(.4+1.4*f),1.-smoothstep(-.034,.039,trunk));
        c=mix(c,leaf+vec3(.016,.024,.022)*(3.-j),mask*.85);
    }
    float under=smoothstep(-.41,1.65,ro.y+rd.y*5.);
    return mix(vec3(.016,.027,.019),c*vec3(.39,.53,.58)+vec3(.033,.042,.036),under);
}
vec3 litter(vec2 p){
    float grain=fbm(p*45.);
    vec3 c=vec3(.116,.063,.032)*(.24+grain*grain*3.);
    for(int i=0;i<3;i++){
        vec2 u=p*(6.+float(i)*2.6)+float(i)*17.;
        vec2 id=floor(u),q=fract(u)-.5;
        float k=hash(id);
        float a=hash(id+3.)*TAU;
        q=mat2(cos(a),sin(a),-sin(a),cos(a))*q;
        q.y+=.061*sin(q.x*7.+k*5.);
        float w=(1.-abs(q.x)*abs(q.x)*7.4)*(.07+.12*k);
        float d=abs(q.y)-w+.052*(grain-.5);
        if(k>.48){
            c*=.45+.55*smoothstep(-.01,.065,d);
            vec3 leaf=mix(vec3(.12,.036,.009),vec3(.32,.142,.039),hash(id+16.));
            leaf*=.55+grain*.64+.29*smoothstep(0.,.02,q.y)+.45*(1.-smoothstep(.0,.016,abs(q.y)));
            c=mix(c,leaf,1.-smoothstep(-.012,.012,d));
        }
    }
    return c*(.19+.54*fbm(p*2.3));
}
vec3 fibres(vec3 p){
    vec3 q=p;
    q.xz*=1.-.46*exp(-1.95*max(-.04,p.y));
    q.xz+=.058*vec2(n3(p*6.),n3(p*7.+12.))+.009*n3(p*29.);
    q*=vec3(41,7,41);
    float r=.76*n3(q)+.24*n3(q*2.2);
    float crack=1.-smoothstep(.025,.145,abs(r+.19*n3(q*3.)+.148*n3(p*68.)-.69));
    crack*=smoothstep(.2,.64,n3(q*.69+2.));
    crack+=.43*(1.-smoothstep(.06,.36,n3(q*2.6)));
    return vec3(crack,r,n3(q*4.3));
}
vec3 render(vec3 ro,vec3 rd){
    float t=.65;
    bool hit=false;
    for(int i=0;i<300;i++){
        vec3 pt=ro+t*rd;
        float d=scene(pt);
        if(d<.00065){hit=true;break;}
        t+=min(.42,d*.53);
        if(t>8.)break;
    }
    vec3 sky=forest(ro,rd);
    if(!hit && t>7.9)return sky;
    vec3 p=ro+t*rd,n=normalAt(p,.0025);
    bool bark=wood(p)<soil(p);
    vec3 l=normalize(vec3(-.85,1.,.43));
    if(uLightMode==2)l=normalize(vec3(1.,.29,.24));
    if(uLightMode==3)l=normalize(vec3(-.38,.77,-1.));
    float ao=1.;
    for(int j=1;j<=5;j++){
        float s=.016*float(j*j);
        ao*=.54+.46*sat(scene(p+s*n)/s);
    }
    ao*=bark?.45+.55*smoothstep(-.01,.21,soil(p)):.24+.76*smoothstep(.0,.26,wood(p));
    float sun=shade(p+.009*n,l);
    vec2 screen=p.xz-l.xz*p.y/l.y;
    if(uLightMode==2)screen=vec2(p.z-p.x*l.z/l.x,p.y-p.x*l.y/l.x);
    sun*=(.18+.94*smoothstep(.43,.63,fbm(screen*2.39+6.)))*smoothstep(-.01,.09,bark?soil(p):wood(p));
    vec3 albedo;
    vec3 ns=n;
    float grit=.57*n3(p*166.)+.43*n3(p*374.);
    if(bark){
        vec3 v=fibres(p);
        vec3 grad=vec3(fibres(p+vec3(.002,0,0)).x,fibres(p+vec3(0,.002,0)).x,fibres(p+vec3(0,0,.002)).x)-v.x;
        grad+=.48*(vec3(n3(p*88.+vec3(.27,0,0)),n3(p*88.+vec3(0,.27,0)),n3(p*88.+vec3(0,0,.27)))-n3(p*88.));
        ns=normalize(n+.76*(grad-n*dot(n,grad)));
        float moss=smoothstep(.60,.73,.48*n3(p*4.)+.26*n3(p*21.)+.26*grit+.20*exp(-4.*p.y)+.13*n.y);
        albedo=mix(vec3(.128,.065,.035),vec3(.47,.347,.216),.43*v.y+.34*v.z+.23*n3(p*8.));
        float lichen=smoothstep(.63,.696,.43*n3(p*10.)+.24*n3(p*37.)+.33*grit);
        albedo=mix(albedo,vec3(.46,.52,.385),.82*lichen);
        albedo*=(1.-.57*v.x)*(.68+.65*v.z);
        albedo=mix(albedo,vec3(.093,.127,.026)*(.06+grit*1.93),moss);
        albedo*=.48+.52*smoothstep(.0,.54,p.y);
    }else albedo=litter(p.xz);
    vec3 ambient=vec3(.27,.36,.44)*(.54+.46*n.y)+vec3(.114,.083,.049);
    vec3 c=albedo*(.69+.62*grit)*(ambient*ao+vec3(3.,2.42,1.42)*sat(dot(ns,l))*sun);
    c+=vec3(.004,.006,.005)+.08*sun*pow(sat(dot(ns,normalize(l-rd))),16.);
    return mix(c,sky,smoothstep(4.1,6.1,t));
}
void main(){
    float phase=TAU*fract(uTime/3.);
    float a=.145*sin(phase);
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(-.19,.52,.49):vec3(.025,.51,.15);
    vec3 ro=target+vec3(3.4*sin(a),1.04+.11*cos(phase),3.4*cos(a));
    vec3 f=normalize(target-ro),r=normalize(cross(f,vec3(0,1,0))),u=cross(r,f);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y*(macro?.264:.735);
    vec2 d=vec2(.26,-.18)*(macro?.264:.735)/uResolution.y;
    vec3 c=.5*(render(ro,normalize(f+r*(uv.x+d.x)+u*(uv.y+d.y)))+
               render(ro,normalize(f+r*(uv.x-d.x)+u*(uv.y-d.y))));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
