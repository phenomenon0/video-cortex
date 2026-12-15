#version 300 es
// Chambered nautilus spiral
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-06-chambered-nautilus-spiral
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform int uLightMode; // 0 studio, 1 neutral, 2 grazing, 3 backlit
uniform int uCamMode;   // 1 macro
out vec4 fragColor;
const float PI=3.14159265359, TAU=6.28318530718;
float sat(float x){return clamp(x,0.,1.);}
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
vec2 screen(){return (2.*gl_FragCoord.xy-uResolution)/min(uResolution.y,.95*uResolution.x);}
float pixel(){return 2./min(uResolution.y,.95*uResolution.x);}
uniform float uTime;
float sq(float x){return x*x;}
const float B=.18, F=.32271898;
float oval(float r,float z,float R){
    return length(vec2(r-.60*R,z*1.04))-.40*R;
}
// Accreting lip, with the preceding coil forming the dorsal wall.
vec4 shell(vec3 p){
    float r=max(.00001,length(p.xy));
    float a=atan(p.y,p.x+1.e-9);
    if(a>0.)a-=TAU;
    float R=1.22*exp(B*a);
    vec4 best=vec4(length(p)-.030,0.,0.,0.);
    for(int j=-1;j<4;j++){
        float t=a-TAU*float(j);
        float end=-1.;
        if(j==-1){
            if(t>1.57)continue;
            end=p.y;
            t=0.;R=1.22;
        }else if(j==0)R=1.22*exp(B*a);
        float d=oval(r,p.z,R);
        float prev=oval(r,p.z,R*F);
        float thick=.0014+(.017+.0016*sin(6.*t)+.0007*sin(17.*t))*R;
        if(max(d,max(-prev,end))<best.x){
            float wall=-d-thick;
            float sept=1.;
            if(t< -1.88){
                float w=(r/R-F)/(1.-F);
                float bow=(w-.51)*(w-.51)*4.+sq(p.z/(.37*R));
                float s=(t+2.29)*2.91+.083*sq(min(t+8.,0.))+.087*sin(4.3*t)+.032*sin(8.7*t)
                        +.51-.56*bow+.18*w+.065*sin(w*5.+t);
                sept=(s-min(0.,floor(s+.5)));
                sept=abs(sept)*.275*max(r,.22*R)-(.00072+(.0049+.00085*sin(7.*t)+.001*w)*R);
            }
            float blend=.002+.012*R;
            float join=min(wall,sept)-.25*blend*sq(max(0.,1.-abs(wall-sept)/blend));
            float solid=max(max(d,-prev-.0006),max(end,join));
            if(solid<best.x)best=vec4(solid,R,t,wall);
        }
        R*=F;
        if(R<.020||r-R>best.x)break;
    }
    // Close the juvenile core around a single hollow first chamber.
    best.x=max(max(best.x,.024-length(p)),p.z);
    return best;
}
float floorDist(vec3 p){return (p.z+.165632*p.x-.03*p.y+.354899)*.986;}
float map(vec3 p){return min(shell(p).x,floorDist(p));}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1.,-1.);
    float h=.00054;
    vec3 g=k.xyy*map(p+k.xyy*h)+k.yyx*map(p+k.yyx*h)+k.yxy*map(p+k.yxy*h)+k.xxx*map(p+k.xxx*h);
    return g*inversesqrt(max(1.e-15,dot(g,g)));
}
// Penumbra estimate after Inigo Quilez, softshadow().
float visibility(vec3 p,vec3 l){
    float t=.002,sh=1.;
    for(int j=0;j<48;j++){
        vec3 q=p+l*t;
        if(q.z>.55||t>1.6)break;
        float d=shell(q).x;
        sh=min(sh,2.8*max(d,0.)/t);
        if(sh<.008)break;
        t+=clamp(.78*d,.001,.16);
    }
    return sh;
}
vec3 shade(vec3 p,vec3 v,vec3 l){
    bool floorHit=floorDist(p)<.00035;
    vec3 n=floorHit?normalize(vec3(.165632,-.03,1)):normalAt(p);
    float sh=visibility(p+n*.0014,l);
    float ao=0.;
    for(int j=1;j<=5;j++){
        float t=.009*float(j*j);
        ao+=sat(map(p+t*n)/t);
    }
    ao*=.2;
    if(floorHit){
        float stone=grain(9.*p.xy)+.35*grain(123.*p.xy);
        return vec3(.037,.056,.067)*(.50+.67*stone+.24*(grain(p.xy*335.)-.5))*(.28+.72*sh)*(.32+.68*ao);
    }
    vec4 m=shell(p);
    float R=max(.04,m.y);
    float r=length(p.xy);
    float cut=smoothstep(-.0018,.0001,p.z);
    float rind=smoothstep(-TAU,-TAU+.12,m.z)*(1.-smoothstep(-.015*R-.001,-.006*R,m.w));
    float f=grain(7.*p.xy+3.*p.z);
    float w=(r/R-F)/(1.-F);
    // Mantle marks lag across the curved flank as the aperture advances.
    float growth=m.z+.36*p.z/R+.083*sin(8.*p.z/R)+.026*f;
    float phi=growth*18.+3.1*noise2(vec2(7.*growth,5.*p.z))+.72*sin(7.*growth);
    float rib=noise2(vec2(growth*192.,p.z*7.))-.5;
    float stain=smoothstep(.14,.61,cos(phi)+.8*(f-.5)+.71*rib+.4*sin(13.*growth));
    vec3 bark=mix(vec3(.84,.60,.37),vec3(.28,.053,.013),stain);
    float front=w+.031*f+.09*p.z/R+.018*sin(5.*m.z+8.*w);
    float layer=noise2(vec2(68.*front,m.z*3.))-.5;
    float fleck=grain(93.*p.xy+32.*p.z)-.5;
    float seam=pow(sat(.5+.5*sin(front*292.+layer*3.)),6.)*smoothstep(.23,.89,R);
    float micro=grain(vec2(282.*front,m.z*16.))-.5;
    vec3 radial=vec3(p.xy/max(r,.0001),0.);
    vec3 tangent=vec3(-radial.y,radial.x,0.);
    vec3 ripple=mix(radial*(layer*.10+micro*.078+.033*seam),tangent*rib*.14,rind);
    n=normalize(n+(1.-cut)*ripple+(.028+.045*cut)*radial*fleck);
    float nv=sat(dot(v,n));
    float film=8.*nv+2.*sat(dot(n,l))+8.*f+17.*front+layer+.55*micro+fleck;
    vec3 opal=cos(film+vec3(.3,2.35,4.4));
    vec3 pearl=vec3(.61,.51,.42)+.064*opal;
    vec3 albedo=mix(mix(pearl,bark,rind),vec3(.85,.67,.43),cut);
    albedo*=.80+.29*f+.11*layer+.08*micro+.13*fleck-.035*seam;
    float sky=sat(.5+.5*n.z);
    vec3 light=mix(vec3(.20,.115,.072),vec3(.26,.32,.39),sky)*ao*(.17+.83*ao)+
        vec3(1.35,1.16,.98)*sat(dot(n,l))*sh;
    vec3 refl=reflect(-v,n);
    float spec=sat(dot(refl,l));
    float glint=1.26*pow(spec,58.)+.52*pow(spec,9.);
    vec3 env=normalize(refl+.46*p);
    float panel=exp(-sq((env.x-.39)/.12)-sq((env.y+.47)/.62))*sat(env.z);
    float window=exp(-sq((refl.x+.38)/.21)-sq((refl.y-.22)/.74))*sat(refl.z);
    vec3 nacre=mix(vec3(.57)+.24*opal,vec3(.42),max(rind,cut));
    vec3 col=albedo*light+nacre*(glint*sh+(.8*window+1.3*panel)*ao*ao);
    col+=vec3(.18,.116,.073)*sq(1.-nv)*ao;
    return col;
}
vec3 render(vec2 uv){
    float phase=TAU*fract(uTime/3.);
    vec3 v=normalize(vec3(.39,-.53,1.));
    vec3 right=normalize(cross(vec3(0,0,1),v)),up=cross(v,right);
    vec3 p=vec3(.18,-.18,-.06)+.916*(right*uv.x+up*uv.y);
    float t=p.z/v.z;
    for(int i=0;i<155;i++){
        float d=map(p-v*t);
        if(d<.00020)break;
        t+=d*.65;
    }
    vec3 l=normalize(vec3(-.75+.69*sin(phase),.66+.79*cos(phase),.88));
    if(uLightMode==2)l=normalize(vec3(-1.,-.35,.28+.08*cos(phase)));
    if(uLightMode==3)l=normalize(vec3(.48+.5*sin(phase),1.,.32));
    return shade(p-v*t,v,l);
}
void main(){
    vec2 uv=spin(-.06)*screen();
    float scale=uCamMode==1?.4:1.;
    if(uCamMode==1)uv=uv*.4+vec2(-.12,.17);
    const vec2 taps[4]=vec2[4](vec2(-.36,-.13),vec2(.13,-.36),vec2(.36,.13),vec2(-.13,.36));
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++)c+=.25*render(uv+scale*pixel()*taps[i]);
    // Narkowicz ACES fitted curve, followed by display encoding.
    c*=.82;
    c=sqrt(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
