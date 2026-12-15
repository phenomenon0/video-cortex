#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;
// Braided tinned copper shielding | electronics/08, see credit.md.
// Hash adapted from David Hoskins, tetrahedral normals after Inigo Quilez,
// ACES approximation by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Local x follows the cable. The cut jacket is the axial datum.
float opening,span,twist;
const float radius=.009, pitch=.0187;
float sq(float x){return x*x;}
float capped(float side,float end,float b){
    vec2 q=vec2(side,end)+b;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-b;
}
// Two counterwound sets of eight carriers. The opposite carrier coordinate
// determines where a group of five wires passes to the other side.
vec4 wires(vec2 cell,float r,float mid,float x,float dir){
    float k=floor(cell.x+.5);
    float width=.78539816*mid*inversesqrt(1.+sq(mid*twist));
    float across=(cell.x-k)*width;
    float lane=clamp(floor(across/pitch+.5),-2.,2.);
    float a=across-lane*pitch;
    float wave=dir*smoothstep(-.27,.27,sin((k+cell.y+.5)*1.57079633))*2.-dir;
    // Slight crown over the top of each pass from wire pack tension.
    float crown=.00165*(1.-sq(lane*.5))*max(wave,0.);
    float h=r-mid-.0093*wave-crown;
    float id=mod(k,8.)*5.+lane+dir*50.;
    float cut=x-span+.012*sin(id*23.7)+.004*cos(id*7.);
    float d=capped(length(vec2(a,h))-radius,cut,.00065);
    // Near the sheared edge the adjacent wire may extend farther.
    if(x>span-.043){
        float next=clamp(lane+sign(a),-2.,2.);
        float other=mod(k,8.)*5.+next+dir*50.;
        float edge=x-span+.012*sin(other*23.7)+.004*cos(other*7.);
        float y=r-mid-.0093*wave-.00165*(1.-sq(next*.5))*max(wave,0.);
        float e=capped(length(vec2(across-next*pitch,y))-radius,edge,.00065);
        if(e<d)return vec4(e,dir,other,edge);
    }
    return vec4(d,dir,id,cut);
}
vec4 scene(vec3 p){
    float x=p.x+.76,r=length(p.yz);
    float jacket=capped(abs(r-.292)-.068,x,.005);
    float white=capped(abs(r-.1265)-.0585,x-1.96,.003);
    float pin=capped(r-.068,x-2.64,.002);
    vec4 hit=vec4(jacket,2.,0.,0.);
    if(white<hit.x)hit=vec4(white,3.,0.,0.);
    if(pin<hit.x)hit=vec4(pin,4.,0.,0.);
    float bound=max(x-span-.025,r-.224-.067*opening);
    if(bound>hit.x)return hit;
    if(bound>.045){hit.x=bound;return hit;}
    float t=clamp(x/span,0.,1.);
    float mid=.2033+opening*.067*sq(sin(PI*t));
    vec2 grid=(atan(p.y,p.z+1.e-8)+vec2(1.,-1.)*x*twist)*(8./TAU);
    vec4 a=wires(grid,r,mid,x,1.),b=wires(grid.yx,r,mid,x,-1.);
    vec4 wire=a.x<b.x?a:b;
    wire.x*=.57;
    return wire.x<hit.x?wire:hit;
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(.00012,-.00012);
    return normalize(sign(k.xyy)*scene(p+k.xyy).x+sign(k.yyx)*scene(p+k.yyx).x+
                     sign(k.yxy)*scene(p+k.yxy).x+sign(k.xxx)*scene(p+k.xxx).x);
}
float visibility(vec3 p,vec3 l){
    float v=1.,t=.002;
    for(int i=0;i<32;i++){
        float d=scene(p+l*t).x;
        v=min(v,3.4*d/t);
        if(v<.01||t>.96)break;
        t+=max(.001,d);
    }
    return smoothstep(.0,1.,v);
}
vec3 studio(vec3 r,vec3 p,vec3 key){
    r=normalize(r+.23*p);
    vec3 c=mix(vec3(.044,.055,.074),vec3(.29,.36,.46),smoothstep(-.15,.83,r.y));
    c+=vec3(2.5,2.32,2.06)*smoothstep(.71,.984,dot(key,r));
    c+=vec3(1.25,1.61,2.1)*exp(-sq((r.z+.53)/.23))*smoothstep(.0,.45,r.y);
    c+=vec3(.93,.86,.76)*exp(-sq((r.y-.18)/.145))*smoothstep(.08,.6,r.z);
    c*=1.-.87*smoothstep(.72,.99,dot(r,normalize(vec3(.6,.57,.5))));
    return c;
}
vec3 sampleCable(vec3 eye,vec3 start){
    vec3 key=normalize(vec3(.43,.86,.34));
    if(uLightMode==2)key=normalize(vec3(-.8,.23,.52));
    if(uLightMode==3)key=normalize(vec3(.1,.43,-.93));
    float floorT=(start.y+.36)/eye.y;
    float t=0.;
    vec4 hit;
    for(int i=0;i<150;i++){
        hit=scene(start-t*eye);
        if(hit.x<.00009||t>floorT)break;
        t+=hit.x;
    }
    if(t>floorT||hit.x>.0002){
        vec3 p=start-floorT*eye;
        vec2 mat=p.xz;
        float grain=vnoise(mat*171.)+.5*vnoise(mat*59.);
        float contact=exp(-4.8*length(vec2(max(p.x+.75,0.),p.z)));
        float sh=visibility(p,key);
        vec3 rubber=vec3(.035,.058,.079)*(.78+.28*grain+.12*vnoise(mat*5.));
        return rubber*(.28+.72*sh)*(.13+.87*exp(-.34*dot(mat,mat)))*(1.-.88*contact);
    }
    vec3 p=start-t*eye;
    vec3 n=normalAt(p);
    vec3 radial=normalize(vec3(0.,p.y,p.z+1.e-8));
    vec3 circ=vec3(0.,radial.z,-radial.y);
    vec2 uv=vec2(p.x,atan(p.y,p.z+1.e-8)/TAU);
    float grit=vnoise(uv*vec2(186.,314.))-.5;
    float draw=vnoise(uv*vec2(7.,428.))-.5;
    float sh=visibility(p+.0007*n,key);
    float ao=1.;
    for(int j=1;j<=4;j++){
        float d=.004*float(j*j);
        ao-=.205*max(0.,1.-scene(p+n*d).x/d);
    }
    float face=max(0.,n.x);
    vec3 col;
    if(abs(hit.y)==1.||hit.y==4.){
        bool copper=hit.y==4.;
        float bare=copper?1.:smoothstep(-.001,-.0001,hit.w);
        float grade=hash12(vec2(hit.z,3.));
        float brush=copper?draw:vnoise(vec2(p.x*43.,hit.z))-.5;
        if(copper)brush=mix(draw,vnoise(p.yz*vec2(39.,320.))-.5,face);
        vec3 ns=normalize(n+circ*(brush*.105+grit*.04)+vec3(grit*.042,0.,0.));
        vec3 r=reflect(-eye,ns);
        vec3 metal=mix(vec3(.82,.83,.84)*(.8+.34*grade),vec3(1.,.375,.146),bare);
        vec3 refl=studio(r,p,key);
        float mask=visibility(p+n*.001,r);
        refl=mix(vec3(.105,.114,.12),refl,.18+.82*mask);
        col=metal*(refl*(.47+.53*sh)+.042)*ao*ao*(1.+.23*brush);
        if(!copper){
            float burr=vnoise(p.yz*vec2(271.,96.));
            float shear=exp(-sq((fract(dot(p.yz,vec2(36.,-28.))+grade)-.5)/.157));
            col+=bare*ao*vec3(.29,.094,.037)*(.13+.61*burr+.89*shear)*(.22+.78*sh);
        }
        if(copper){
            // A compressed, burnished edge and diagonal shear marks on the cut.
            float tool=dot(p.yz,vec2(.81,.59));
            float shear=vnoise(vec2(tool*243.,p.z*28.));
            float glint=exp(-sq((tool+.019+.002*shear)/.021));
            vec3 end=vec3(.61,.171,.056)*(.44+.45*shear+glint*1.06)
                       +glint*vec3(.21,.17,.095);
            col=mix(col+metal*.028,end,smoothstep(.85,.995,face));
        }
    }else{
        bool pvc=hit.y==2.;
        float cut=smoothstep(.8,.995,face);
        float score=vnoise(p.yz*vec2(22.,301.))-.5;
        vec3 ns=normalize(n+(circ*(draw*.07+grit*.15)+vec3(grit*.07,0.,0.))*(pvc?1.:.24));
        vec3 base=pvc?vec3(.014,.018,.025)*(1.+.33*grit+.19*draw)+cut*(.015+.016*score):
                      vec3(.87,.813,.714)*(1.+.055*grit+.12*cut*score);
        float nd=dot(ns,key);
        float k=pvc?max(0.,.18+.82*nd):.5*(nd+sqrt(nd*nd+.18));
        float rim=max(dot(ns,normalize(vec3(-.2,.65,-.78))),0.);
        float spec=pow(max(0.,dot(ns,normalize(eye+key))),pvc?22.:58.);
        col=base*(vec3(.139,.17,.216)+.91*sh*k+vec3(.31,.48,.72)*rim);
        col+=vec3(.8,.9,1.)*(.105*spec*sh+.16*pow(rim,6.)+.08*pow(1.-clamp(dot(ns,eye),0.,1.),3.));
        if(!pvc)col*=.68+.32*smoothstep(.0,.26,p.x+.76-span);
        col*=ao*ao;
    }
    return col*mix(.38,1.,smoothstep(-.36,-.02,p.y));
}
void main(){
    opening=clamp(uOpen,0.,1.);
    span=1.4-.26*opening;
    twist=3.65*1.4/span;
    float a=TAU*fract(uTime/3.);
    float az=.56+.19*sin(a),el=.56+.165*cos(a);
    vec3 eye=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    float roll=.235;
    vec3 u=right*cos(roll)+up*sin(roll),v=up*cos(roll)-right*sin(roll);
    float pixel=(uCamMode==1?.93:2.39)/uResolution.y;
    vec3 target=uCamMode==1?vec3(.27,.028,0.):vec3(.36,-.034,0.);
    vec2 xy=gl_FragCoord.xy-.5*uResolution;
    vec3 start=target+eye*3.+(xy.x*u+xy.y*v)*pixel;
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 d=vec2(.375,.125);
        if(i==1)d=vec2(-.125,.375);
        if(i>=2)d=i==2?vec2(-.375,-.125):vec2(.125,-.375);
        c+=sampleCable(eye,start+pixel*(u*d.x+v*d.y))*.25;
    }
    c=max(c,vec3(.002));
    c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
    c=pow(c,vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
