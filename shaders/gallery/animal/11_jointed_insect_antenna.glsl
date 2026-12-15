#version 300 es
// Jointed insect antenna
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-11-jointed-insect-antenna
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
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
uniform int uCamMode,uLightMode;
uniform float uOpen;
float px;
vec3 L;
vec3 light(vec3 c,vec3 n,float gloss,float ao){
    vec3 h=normalize(L+vec3(0,0,1));
    float spec=sat(dot(n,h));
    float rim=sat(dot(n,normalize(vec3(.74,.62,-.19))));
    return ao*(c*(vec3(.135,.175,.19)+vec3(1.5,1.16,.79)*sat(dot(n,L)))+
        gloss*(vec3(.80,.93,1.)*(.23*pow(spec,18.)+1.3*pow(spec,135.))
        +vec3(1.,.65,.26)*pow(rim,5.))+c*vec3(3.,1.4,.43)*pow(rim,3.));
}
vec3 grove(vec2 p){
    float f=.56*noise2(spin(.42)*p*1.6+2.)+.29*noise2(spin(-.78)*p*2.8+4.)+.24*p.y+.08*p.x;
    vec3 c=mix(vec3(.006,.021,.022),vec3(.135,.235,.128),smoothstep(.22,.97,f));
    for(int i=0;i<56;i++){
        float s=float(i);
        vec2 a=vec2(rand(vec2(s,1)),rand(vec2(s,3)))*vec2(3,2.5)-vec2(1.5,1.25);
        float r=.04+.29*rand(vec2(s,4));
        c+=vec3(.95,1.,.61)*(.008+.105*rand(vec2(s,7)))*smoothstep(-.7,.9,a.y)*
           (1.-smoothstep(.66*r,1.23*r,length(p-a)));
    }
    return c;
}
vec2 hex(vec2 p){
    vec2 g=vec2(1.,1.73205);
    vec2 a=mod(p+.5*g,g)-.5*g,b=mod(p,g)-.5*g;
    return dot(a,a)<dot(b,b)?a:b;
}
const vec2 root=vec2(-.665,-.444);
vec3 head(vec2 p,vec3 bg){
    vec2 q=(p-vec2(-.98,-1.05))/.84;
    float d=length(q);
    if(d>1.+px*2.)return bg;
    vec3 n=vec3(q,sqrt(max(0.,1.-dot(q,q))));
    vec2 uv=p+.13*n.z;
    float g=grain(uv*87.);
    vec2 socket=spin(-1.04)*(p-root);socket.x*=1.38;
    float r=length(socket);
    float pit=length(hex(uv*34.+2.*vec2(noise2(uv*21.),noise2(uv*17.))));
    vec3 tint=mix(vec3(.029,.007,.003),vec3(.29,.077,.015),sat(.56*g+.63*grain(uv*8.)-.38*gauss(pit/.17)));
    n=normalize(n+vec3(.18*(g-.5),.17*(noise2(uv*188.)-.5),0));
    vec2 e=spin(-.37)*(p-vec2(-1.055,-.815))/vec2(.405,.304);
    float de=length(e);
    float ao=(1.-.78*gauss((de-1.)/.08))*(1.-.85*gauss(r/.165));
    vec3 c=light(tint,n,.42,ao);
    if(de<1.){
        float h=sqrt(max(0.,1.-dot(e,e)));
        vec2 grid=e*vec2(22,16)*(1.23-.24*h);
        vec2 v=hex(grid);
        float facet=rand(floor((grid-v)*3.+.5));
        float edge=max(abs(v.x),dot(abs(v),vec2(.5,.866)));
        vec3 en=normalize(vec3(spin(.37)*(e*vec2(.72,.93)+.32*v),h));
        c=light(mix(vec3(.011,.005,.008),vec3(.11,.038,.012),sat(facet*.54+.28*e.y)),en,.82,
                (.98-.68*smoothstep(.39,.51,edge))*smoothstep(.0,.27,h));
    }
    if(r<.156){
        float roll=(r-.114)/.024;
        vec3 sn=normalize(vec3(.35,.51,.65)+vec3(spin(1.04)*socket*roll*10.,0));
        vec3 lip=light(tint*.85,sn,.43,.26+.73*gauss(roll));
        c=mix(c,lip,1.-smoothstep(.136,.156,r));
    }
    return mix(c,bg,smoothstep(1.-px,1.+px,d));
}
float radius(float j,float t){
    if(j<.5)return .046+.028*smoothstep(.22,.87,t)+.022*gauss(t/.155)-.023*smoothstep(.94,1.,t)+.004*gauss((t-.92)/.035);
    if(j<1.5)return .05+.028*pow(max(0.,sin(PI*t)),.65)-.016*t;
    float r=(.976+.048*rand(vec2(j,43)))*mix(.048,.011,pow((j-2.)/25.,1.3));
    return r*(.69+.31*smoothstep(.03,.69,t)+.02*gauss((t-.77)/.15)-.29*smoothstep(.8,.988,t));
}
// Short recumbent setae on the head, growing away from the eye margin.
vec3 pile(vec2 p,vec3 c){
    if(length(p-vec2(-.98,-1.05))>.916)return c;
    const float spacing=.041;
    vec2 cell=floor(p/spacing);
    for(int k=0;k<25;k++){
        vec2 id=cell+vec2(k%5-2,k/5-2);
        vec2 a=spacing*(id+vec2(rand(id),rand(id+42.)));
        vec2 q=(a-vec2(-.98,-1.05))/.84;
        float r=length(q);
        if(r>1.||length(a-root)<.138||length(spin(-.37)*(a-vec2(-1.055,-.815))/vec2(.405,.304))<1.015)continue;
        vec2 v=spin(-.78+.94*rand(id+13.))*q*(.011+.057*rand(id+31.));
        float w=sat(dot(p-a,v)/max(.000001,dot(v,v)));
        float d=length(p-a-w*v);
        c*=1.-.5*gauss(length(p-a)/.0034);
        float width=.0016*(1.-.96*w);
        float opacity=sat(width/px)*(1.-smoothstep(max(0.,width-px),width+px,d));
        c=mix(c,mix(vec3(.04,.009,.002),vec3(.93,.54,.15),w*.86),opacity*.87);
    }
    return c;
}
// Orthographic depth composites. The next segment always starts at the
// previous endpoint. Distal flexure lags the scape, with no axial stretch.
vec3 sampleAt(vec2 p){
    vec3 col=pile(p,head(p,grove(p)));
    float phase=TAU*fract(uTime/3.);
    vec2 a=root;
    float z=-1.,hairZ=-1.,alpha=0.; vec3 hairColor=vec3(0);
    for(int i=0;i<27;i++){
        float j=float(i),f=max(0.,(j-2.)/24.);
        float swing=.178*sin(phase-1.4*f)+.056*sin(phase*2.+.4-2.7*f);
        float ang=i==0?1.15+.081*sin(phase):i==1?.994+swing*.7:
            .94-1.66*f+.046*sin(7.*f)+swing+.108*f*f*sin(3.*phase-5.*f);
        vec2 axis=vec2(cos(ang),sin(ang)),side=vec2(-axis.y,axis.x);
        float len=i==0?.517:i==1?.172:.071-.006*f+.004*(rand(vec2(j,3))-.5);
        vec2 b=a+axis*len;
        vec2 q=vec2(dot(p-a,axis),dot(p-a,side));
        if(abs(q.y)<.22 && q.x>-.1 && q.x<len+.19){
            float t=sat(q.x/len),r=radius(j,t);
            vec2 off=q-vec2(t*len,0);
            float d=length(off);
            float h=sqrt(max(0.,r*r-d*d));
            if(d<r+px && h>=z){
                float slope=(radius(j,sat(t-.01))-radius(j,sat(t+.01)))/(.02*len);
                if(t==0.||t==1.)slope=0.;
                float u=atan(q.y,h+.00001);
                vec2 st=vec2(t*len*24.+j*14.,u*18.);
                float freckles=grain(st*vec2(4.,.47));
                float fibre=.48*grain(st+.29*freckles)+.52*freckles;
                vec3 n=normalize(vec3(axis*(off.x/r+slope)+side*(off.y/r+.31*(fibre-.5)),h/r));
                float fold=smoothstep(.83,.985,t);
                float seam=gauss(t/.18)+.82*gauss((1.-t)/.1);
                vec3 amber=mix(vec3(.063,.014,.006),vec3(.235,.057,.012),sat(fibre*.79+.34*t-.27*f));
                amber+=vec3(.064,.028,.005)*gauss((t-.81+.085*(freckles-.5))/.098)*(.2+freckles)*smoothstep(.5,2.,j);
                amber=mix(amber,vec3(.04,.012,.005)*(.55+freckles),fold);
                vec3 shell=light(amber,n,.37,1.-.76*seam);
                col=mix(col,shell,1.-smoothstep(r-px,r+px,d));
                z=h;
            }
            for(int k=0;k<40;k++){
                if(i>1&&k>=17)break;
                vec2 seed=vec2(j,k);
                float az=TAU*rand(seed),s=.14+.76*rand(seed+9.);
                float R=radius(j,s);
                vec3 radial=vec3(side*cos(az),sin(az));
                vec3 base=vec3(a+axis*s*len,0)+radial*R*.985;
                vec3 hair=(radial*(.38+.71*rand(seed+4.))+vec3(axis,0))*(.012+.056*rand(seed+23.));
                float w=sat(dot(p-base.xy,hair.xy)/dot(hair.xy,hair.xy));
                vec2 curve=.24*radial.xy*length(hair);
                vec2 delta=p-base.xy-w*hair.xy-curve*w*(1.-w);
                vec2 tangent=hair.xy+curve*(1.-2.*w);
                w=sat(w+dot(delta,tangent)/max(1.e-8,dot(tangent,tangent)));
                float distanceToHair=length(p-base.xy-w*hair.xy-curve*w*(1.-w));
                float depth=base.z+w*hair.z;
                if(depth>hairZ && distanceToHair<.003+px){
                    float width=(.0011+.0009*rand(seed+2.))*(1.-.92*w);
                    float cover=sat(width/px)*(1.-smoothstep(max(0.,width-px),width+px,distanceToHair));
                    if(cover>.001){
                        hairColor=mix(vec3(.028,.008,.003),vec3(.9,.5,.16),sat(.16+.51*radial.y+.39*w)*(.16+.84*smoothstep(.0,.45,w)));
                        hairZ=depth;alpha=cover;
                    }
                }
            }
        }
        a=b;
    }
    return mix(col,hairColor,alpha*smoothstep(-px,px,hairZ-z));
}
void main(){
    float zoom=uCamMode==1?.405:1.;
    px=zoom*max(2./uResolution.y,2.68/uResolution.x);
    L=normalize(uLightMode==2?vec3(-1,.24,.085):uLightMode==3?vec3(.5,.74,-.45):vec3(-.49,.79,.61));
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px+(uCamMode==1?vec2(-.335,.113):vec2(0));
    vec3 c=.25*(sampleAt(p+px*vec2(-.36,-.13))+sampleAt(p+px*vec2(.13,-.36))+
                  sampleAt(p+px*vec2(.36,.13))+sampleAt(p+px*vec2(-.13,.36)));
    // Krzysztof Narkowicz ACES filmic fit.
    c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
    c=pow(c,vec3(.45455));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
