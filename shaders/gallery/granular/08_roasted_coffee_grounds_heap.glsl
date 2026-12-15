#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// 08 Roasted coffee grounds heap | uOpen: espresso to French press
// Original provenance: credit.md#shader-granular-lib-08-roasted-coffee-grounds-heap
// Hash adapted from David Hoskins. Filmic curve by Krzysztof Narkowicz.
// See THIRD_PARTY_NOTICES.md. Original tetrahedral normal credited to Inigo Quilez.
const float TAU=6.283185307;
float size,grind;
vec3 hash(vec2 p){
    vec3 a=fract(p.xyx*vec3(.1031,.1030,.0973));
    a+=dot(a,a.yxz+33.33);
    return fract((a.xxy+a.yxx)*a.zyx);
}
float noise(vec2 p){
    vec2 i=floor(p),u=fract(p);
    u=u*u*(3.-2.*u);
    return mix(mix(hash(i).x,hash(i+vec2(1,0)).x,u.x),
               mix(hash(i+vec2(0,1)).x,hash(i+1.).x,u.x),u.y);
}
const mat2 R=mat2(.8,.6,-.6,.8);
// Signed depth of the compacted bed. The pour drifts as the pile grows.
float bed(vec2 p){
    float r=length(p);
    vec2 q=p+vec2(.14,.045)*(1.-smoothstep(0.,1.45,r));
    q.y*=1.09;
    float d=sqrt(dot(q,q)+.011);
    vec2 flow=q/(.25+d);
    float run=(noise(flow*6.+p*1.35)-.5)*.078+(noise(p*4.3)-.5)*.061;
    float b=(1.335+.072*grind-d+run)*mix(.745,.63,grind);
    return b+.037*(noise(R*p*12.)-.5)+.019*(noise(p*27.)-.5);
}
// Upper envelope of fractured pieces. Each footprint may cross its cell.
// Return elevation, roast identity, distance inside edge and flake tag.
vec4 chips(vec2 uv,float b){
    vec2 base=floor(uv);
    vec4 best=vec4(-1.,0.,0.,0.);
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++){
        vec2 id=base+vec2(i,j);
        vec3 s=hash(id);
        vec2 v=uv-id-.09-.82*s.xy;
        if(dot(v,v)>.54) continue;
        vec3 h=hash(id+47.2);
        float travel=-b;
        if(b<0.) travel*=.54+.97*noise(id*.085)+.23*noise(id*.36);
        float outflow=smoothstep(-.035,.19,travel);
        float radius=(.21+.43*h.x)*(1.-outflow*.29);
        float runout=.009+.48*h.z*h.z*h.z*h.z*h.z;
        radius*=1.-smoothstep(runout*.42,runout,travel);
        vec2 axis=normalize(hash(id+13.4).xy-.5+vec2(.0001));
        vec2 q=vec2(dot(v,axis),dot(v,vec2(-axis.y,axis.x)));
        float flake=step(.978,fract(7.9*h.z));
        q.y*=1.+.83*h.y+1.7*flake;
        float edge=radius-max(max(abs(q.x)*.89,abs(q.y)),max(abs(.81*q.x+.72*q.y),abs(.59*q.x-.87*q.y)));
        float z=min(1.68*edge,radius*(.36+.48*s.z)+q.x*(h.y-.45)+q.y*.32);
        if(z>best.x) best=vec4(z,s.z,edge,flake);
    }
    return best;
}
vec4 surface(vec2 p){
    float b=bed(p);
    // Low tongues of spilled fines, arrested at different distances.
    if(b<.06){
        float apron=smoothstep(.43,.83,noise(p*4.1)+.16*(noise(p*16.)-.5));
        b+=.049*apron*(1.-smoothstep(-.026,.06,b));
    }
    vec2 poreUV=R*p/size;
    p+=size*.105*(vec2(noise(poreUV*3.),noise(poreUV*3.+27.))-.5);
    vec4 a=chips(p/size,b);
    vec4 f=chips(R*p/(size*.446)+17.,b);
    f.x=f.x*.446+.058*(1.-smoothstep(0.,.03,-b));
    vec4 c=a.x>f.x?a:f;
    float spill=smoothstep(0.,.054,-b);
    c.x=max(b,0.)+size*max(c.x,.025*(1.-spill));
    return c;
}
float height(vec2 p){return max(0.,surface(p).x);}
float visibility(vec3 p,vec3 l){
    float t=.113*size,vis=1.;
    for(int i=0;i<22;i++){
        vec3 q=p+t*l;
        float h=i<12?height(q.xz):max(0.,bed(q.xz)+size*.24);
        vis=min(vis,.5+2.20*(q.y-h+.0006)/t);
        if(vis<.01||t>3.2) break;
        t*=1.46;
    }
    return clamp(vis,0.,1.);
}
vec3 photograph(vec2 uv){
    bool closeup=uCamMode==1;
    vec3 target=closeup?vec3(-.32,.265,.86):vec3(0.,.198,0.);
    vec3 eye=target+vec3(0.,2.82,5.6);
    vec3 fw=normalize(target-eye);
    vec3 ray=normalize(fw+(closeup?.169:.523)*(vec3(uv.x,0,0)+uv.y*vec3(0.,-fw.z,fw.y)));
    float end=-eye.y/ray.y;
    float t=max((1.17-eye.y)/ray.y,(-eye.z+2.35)/ray.z),last=t;
    bool hit=false;
    for(int i=0;i<214;i++){
        if(t>=end)break;
        vec3 q=eye+ray*t;
        float b=bed(q.xz);
        float gap=q.y-max(0.,b+.05*(1.-smoothstep(.06,.09,b)));
        if(gap<size*.86)gap=q.y-height(q.xz);
        if(gap<.00018){hit=true;break;}
        last=t;
        t+=gap>size*.86?.46*(gap-size*.67):gap*.39;
    }
    if(hit){
        for(int i=0;i<6;i++){
            float m=.5*(last+t);
            vec3 q=eye+ray*m;
            if(q.y>height(q.xz))last=m;else t=m;
        }
    }else t=end;
    vec3 p=eye+ray*t;
    vec4 c=surface(p.xz);
    p.y=max(c.x,0.);
    float phase=TAU*fract(uTime/3.);
    // Changing azimuth exposes fracture planes without moving the bed.
    float angle=1.22+1.25*sin(phase+.285);
    vec3 l=normalize(vec3(sin(angle),.70+.17*cos(phase),-cos(angle)));
    if(uLightMode==2)l=normalize(vec3(-1.,.31,.2));
    if(uLightMode==3)l=normalize(vec3(.15,.49,-1.));
    float shadow=visibility(p,l);
    vec3 col;
    if(c.x<=.0001){
        // Short-range occlusion at the contact patch of each loose crumb.
        vec2 a=vec2(.14*size,0.);
        float contact=(height(p.xz+a)+height(p.xz-a)+height(p.xz+a.yx)+height(p.xz-a.yx))/size;
        float proximity=exp(-12.*max(0.,-bed(p.xz)));
        float pool=exp(-.255*dot(p.xz+.5*l.xz,p.xz+.5*l.xz));
        vec3 glaze=vec3(.345,.368,.368)*(.94+.06*noise(p.xz*75.));
        col=glaze*exp(-2.7*contact)*(.163+shadow*(.10+pool*1.16))*(1.-.77*proximity);
        col+=vec3(.15)*pow(max(0.,dot(reflect(ray,vec3(0,1,0)),l)),12.)*shadow;
    }else{
        vec2 e=vec2(closeup?.00076:.00165,0.);
        vec3 n=normalize(vec3(height(p.xz-e)-height(p.xz+e),2.*e.x,height(p.xz-e.yx)-height(p.xz+e.yx)));
        float pores=(noise(p.xz*376.+p.y*173.)+noise(p.yz*441.+p.x*247.))*.5;
        float dust=(noise(R*p.xz*184.-p.y*97.)+noise(p.xy*215.-p.z*110.))*.5;
        vec3 grit=vec3(dust-.5,pores-.5,noise(p.xz*273.)-.5);
        n=normalize(n+1.19*grit);
        float roast=c.y*c.y;
        vec3 bean=mix(vec3(.027,.011,.005),vec3(.117,.047,.019),roast);
        bean=mix(bean,vec3(.32,.165,.062),c.w);
        float ao=.38+.62*smoothstep(.0,.25,c.z);
        float flank=dot(normalize(vec3(p.x*.61,1.,p.z*.73)),l);
        ao*=.82+.21*smoothstep(-.15,.78,flank);
        vec3 albedo=bean*(.44+.66*pores+.46*dust)*ao;
        float diffuse=max(0.,dot(l,n));
        float gloss=pow(max(0.,dot(n,normalize(l-ray))),34.);
        col=albedo*(vec3(.50,.51,.54)+.22*n.y+.54*max(0.,dot(n,vec3(-.76,.42,.49)))+vec3(2.36,2.21,2.01)*shadow*diffuse)
             +shadow*gloss*ao*(.021+.18*pores*pores);
    }
    return col;
}
void main(){
    grind=clamp(uOpen,0.,1.);
    size=mix(.033,.077,grind);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 x=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 d=vec2(i%2,i/2)-.5;
        x+=.25*photograph(uv+mat2(.45,.22,-.22,.45)*d/uResolution.y);
    }
    x*=1.-.34*dot(uv,uv);
    x=(x*(2.51*x+.03))/(x*(2.43*x+.59)+.14);
    x=pow(max(x,vec3(.001)),vec3(1./2.2));
    if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
    fragColor=vec4(x,1.);
}
