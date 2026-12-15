#version 300 es
// Snake scales
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-12-snake-scales
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;
const float PI=3.14159265359, TAU=6.28318530718;
float sat(float x){return clamp(x,0.,1.);}

float gauss(float x){return exp(-x*x);}
mat2 spin(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float rand(vec2 cell){
    uvec2 k=uvec2(ivec2(cell)); uint h=k.x*1597334677u+k.y*3812015801u+1136930381u;
    h=(h^(h>>16u))*2246822519u;return float(h^(h>>13u))/4294967295.;
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(rand(i),rand(i+vec2(1,0)),f.x),mix(rand(i+vec2(0,1)),rand(i+1.),f.x),f.y);
}
float grain(vec2 p){return .52*noise2(p)+.30*noise2(3.7*p)+.18*noise2(12.6*p);}
uniform float uTime;
uniform int uCamMode,uLightMode;
// Filmic fit by Krzysztof Narkowicz.
vec3 film(vec3 x){return sqrt(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.));}
// Each row contributes the first tip reaching this sample. The earlier
// plate covers its neighbour. At the keel it also covers the next root.
float front(float y){return .5-.70*pow(2.*abs(y),1.85);}
vec2 candidate(vec2 p,float row){
    float off=mod(row,1.);
    return vec2(ceil(p.x-off-front(p.y-row))+off,row);
}
vec3 skin(vec2 uv,vec3 T,vec3 B,vec3 N,vec3 L){
    vec2 p=uv+.23*vec2(noise2(uv*.54),noise2(uv*.72+35.))-.115;
    float r=floor(2.*p.y)*.5;
    vec2 a=candidate(p,r),b=candidate(p,r+.5);
    vec2 id=a.x<b.x?a:b;
    vec2 q=p-id;
    float seed=rand(id*2.);
    float y=q.y,ay=abs(y);
    float lip=front(y)-q.x;
    float root=min(1.-lip,q.x+.5-front(.5-ay));
    float t=sat(root/max(.001,root+lip));
    float mid=y+.027*sin(4.*q.x+seed*5.)*(1.-t);
    float keel=gauss(mid/(.042+.031*seed))*(.48+.52*sin(PI*t));
    float stria=noise2(vec2(q.x*8.,y*123.)+id*11.)-.5;
    float grit=noise2(uv*112.)-.5;
    float edge=exp(-lip*47.);
    vec2 slope=vec2(-.054+.16*q.x,.51*y+.32*keel*mid/.052)+edge*vec2(.26,1.45*y);
    slope+=vec2(grit*.022,stria*.075);
    vec3 n=normalize(N+slope.x*T+slope.y*B);
    float m=.56*grain(uv*3.)+.44*grain(q*22.+id*8.);
    float spot=noise2(id*vec2(.72,1.4)+3.)+.25*(m-.5);
    float band=abs(id.y-1.5+.48*(m-.5)+.17*(seed-.5)+.125*sin(.94*uv.x));
    float freckles=smoothstep(.56,.74,grain(q*vec2(17.,31.)+id*12.)+.32*(m-.5));
    vec3 ink=vec3(.021,.026,.023);
    vec3 color=mix(ink,vec3(.135,.151,.057),smoothstep(.41,.7,spot));
    color=mix(color,vec3(.49,.315,.117),1.-smoothstep(.35,.70,band));
    color*= (.64+.58*seed)*(.53+.92*m+.13*stria+.14*grit);
    color=mix(color,ink,freckles*(.15+.59*seed));
    color+=vec3(.076,.052,.024)*(.32*keel+edge+.27*gauss((lip-.06)/.035));
    color*=.72+.35*smoothstep(.0,.24,root);
    // Project the shadow of the covering lip onto the exposed scale.
    float shadowReach=max(0.,-dot(T,L)+sign(y)*dot(B,L)*2.2*(.5-ay));
    float ao=.18+.82*smoothstep(0.,.060+.065*shadowReach,root);
    vec3 H=normalize(L+vec3(0,0,1));
    float shine=pow(max(0.,dot(H,n)),115.+68.*(seed-.5));
    vec3 c=color*(vec3(.09,.125,.16)+vec3(1.,.92,.77)*max(0.,dot(n,L)));
    c+=vec3(.96,.99,1.)*(.38*shine*(.65+.75*m+.36*stria)+.051*pow(1.-sat(n.z),3.)*smoothstep(-.4,.4,dot(N,L)));
    vec3 sky=normalize(vec3(.05,-.64,.77));
    c+=vec3(.066,.108,.134)*pow(max(0.,dot(n,sky)),33.)*(.55+.5*m);
    return c*ao+.002;
}
vec3 render(vec2 screenPos,vec3 light){
    vec2 p=spin(-.46)*screenPos*(uCamMode==1?.425:1.08)+vec2(0.,.18);
    vec2 d=p+vec2(0,4.7);

    float y=length(d)-4.7;
    if(abs(y)>1.){
        // Floor touches the belly at z=-.84. Test the light ray against
        // the local elliptical cross section in unit-circle space.
        vec2 org=vec2(y,-1.);
        vec2 ray=vec2(dot(normalize(d+vec2(0.,1.e-6)),light.xy),light.z/.84);
        float dist=max(0.,-dot(org,ray)/max(.001,dot(ray,ray)));
        float sun=smoothstep(.73,1.27,length(org+ray*dist))*max(0.,light.z);
        float bed=grain(p*4.)*(.42+sun);
        return vec3(.088,.069,.043)*(.12+bed)*smoothstep(.85,1.63,abs(y))+.002;
    }
    float arc=atan(d.x,d.y)*4.7;
    vec2 radial=normalize(d);
    vec3 T=vec3(radial.y,-radial.x,0),U=vec3(radial,0.);
    float z=sqrt(max(0.,1.-y*y));
    vec3 N=normalize(U*y*.84+vec3(0,0,z)),B=cross(N,T);
    return skin(vec2(arc*4.25,asin(y)*5.75),T,B,N,light);
}
void main(){
    float phase=TAU*fract(uTime/3.);
    vec3 L=normalize(vec3(-.1+.52*cos(phase),.55+.83*sin(phase),.89));
    if(uLightMode==2)L=normalize(vec3(-1.,.4,.20));
    if(uLightMode==3)L=normalize(vec3(.2,1.,-.12));
    vec3 sum=vec3(0);
    const vec2 taps[4]=vec2[4](vec2(-.36,-.13),vec2(.13,-.36),vec2(.36,.13),vec2(-.13,.36));
    for(int i=0;i<4;i++)sum+=render((2.*(gl_FragCoord.xy+taps[i])-uResolution)/uResolution.y,L);
    vec3 rgb=film(sum*.25);
    if(uLightMode==1)rgb=vec3(dot(rgb,vec3(.2126,.7152,.0722)));
    fragColor=vec4(rgb,1);
}
