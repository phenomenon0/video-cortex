#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-00-common
// Volume scene coordinates: floor y=-1, medium bounded by an ellipsoid.
// Light direction points from the sample toward the source.
uniform float uTime;
uniform vec2 uResolution;
uniform int uReference, uDebug;
vec3 domainExtent();
struct Lamp {
    vec3 dir;
    float reach;
    vec3 irradiance;
};
Lamp distant(vec3 direction, vec3 power) {
    return Lamp(normalize(direction), 8., power);
}
float segmentTransmission(float extinctionCoefficient, float distance) {
    return exp(-extinctionCoefficient * distance);
}
float phaseHG(float mu, float g) {
    float d = 1. + g * g - 2. * g * clamp(mu, -1., 1.);
    return (1. - g * g) / (12.5663706 * d * sqrt(d));
}
float lattice(vec3 cell) {
    uvec3 c = uvec3(ivec3(cell));
    uint h = c.x * 1597334677u + c.y * 3812015801u + c.z * 2798796415u;
    h = (h ^ (h >> 16u)) * 2246822519u;
    return float((h ^ (h >> 13u)) >> 8u) / 16777216.;
}
float grain(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    f = f * f * (3. - 2. * f);
    vec4 a = vec4(lattice(i), lattice(i + vec3(0, 1, 0)), lattice(i + vec3(0, 0, 1)),
                  lattice(i + vec3(0, 1, 1)));
    i.x += 1.;
    vec4 b = vec4(lattice(i), lattice(i + vec3(0, 1, 0)), lattice(i + vec3(0, 0, 1)),
                  lattice(i + vec3(0, 1, 1)));
    vec4 v = mix(a, b, f.x);
    return mix(mix(v.x, v.y, f.y), mix(v.z, v.w, f.y), f.z);
}
float billow(vec3 p) {
    return .56 * grain(p) + .29 * grain(p * 2.07 + 3.1) + .15 * grain(p * 4.19 - 2.8);
}
vec2 volumeSpan(vec3 o, vec3 d) {
    vec3 extent = domainExtent();
    vec3 a = o / extent, b = d / extent;
    float v = dot(a, b), q = dot(b, b);
    float h = v * v - q * (dot(a, a) - 1.);
    if (h <= 0.)
        return vec2(1., 0.);
    return (-v + vec2(-1., 1.) * sqrt(h)) / q;
}
float envelope(vec3 p) {
    return 1. - smoothstep(.77, 1., length(p / domainExtent()));
}

// Coefficients per unit length for the component-resolved studies.
struct Medium {
    vec3 extinction;
    vec3 scattering;
    vec3 emission;
    float g;
};
// Integral of exp(-sigma*x) over a constant segment, including the vacuum limit.
vec3 segmentWeight(vec3 sigma, float ds) {
    vec3 x = sigma * ds;
    vec3 exact = (1. - exp(-x)) / max(sigma, vec3(1.e-20));
    return mix(exact, ds * (1. - .5 * x + x * x / 6.), lessThan(x, vec3(.002)));
}

float gaussianProfile(float offset) {
    return exp(-offset * offset);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-03-moving-oculus
// Moving Oculus
const float anisotropy = 0.24;
const vec3 albedo = vec3(0.96, 0.91, 0.84), ambient = vec3(0.025, 0.033, 0.05);
const vec3 skyLow = vec3(0.012, 0.01584, 0.024), skyHigh = vec3(0.02, 0.0264, 0.04);
uniform int uCamMode,uLightMode,uLoop;
const float TAU=6.283185307;
const vec2 center=vec2(.64,-.30);
const float radius=.46;
out vec4 fragColor;
float angle;
vec2 slope, pool;
vec3 domainExtent(){return vec3(5.6,2.6,5.6);}
float density(vec3 p){
    vec3 q=p+vec3(.095*cos(angle),.025*sin(angle),.06*sin(angle));
    float curl=grain(q*2.4+.7);
    float n=billow(q*vec3(4.,7.,4.)+curl*1.8);
    float layer=gaussianProfile((p.y+.21+.38*(curl-.5)+.24*(n-.5))/.25);
    float filaments=grain(q*vec3(12.,35.,15.)+n*4.);
    return .060+.15*n+layer*.42*smoothstep(.23,.77,n)*(.35+1.4*filaments);
}
// Clip the light by both lips of the short throat. Solar disk broadens with throw.
Lamp lighting(vec3 p){
    vec2 q=p.xz-center+slope*(1.5-p.y);
    float r=max(length(q),length(q+.075*slope));
    float w=.003+.014*max(0.,1.575-p.y);
    return distant(vec3(slope.x,1.,slope.y),vec3(21.,14.1,6.85)*(1.-smoothstep(radius-w,radius+w,r)));
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-render
float extinction(vec3 p){return density(p)*envelope(p);}
float marchLight(vec3 p,Lamp lamp,int count){
    float stop=min(lamp.reach,volumeSpan(p,lamp.dir).y);
    if(lamp.dir.y>0.)stop=min(stop,(1.5-p.y)/lamp.dir.y);
    float ds=max(0.,stop)/float(count),tau=0.;
    for(int i=0;i<count;i++)tau+=ds*extinction(p+lamp.dir*((float(i)+.5)*ds));
    return exp(-tau);
}
float lightTransmission(vec3 p,Lamp l){return marchLight(p,l,uReference!=0?32:12);}
float stone(vec2 uv){
    vec3 p=vec3(uv,1.7);
    return .52*billow(p*3.)+.31*billow(p*23.)+.17*grain(p*175.);
}
float groove(float x,float width,float aa){
    return 1.-smoothstep(width-aa,width+aa,abs(x));
}
float room(vec3 o,vec3 d,out vec3 c){
    float b=dot(o.xz,d.xz),a=dot(d.xz,d.xz);
    float t=(sqrt(b*b+a*(25.-dot(o.xz,o.xz)))-b)/a;
    float ty=(d.y>0.?1.5-o.y:-1.-o.y)/(abs(d.y)<.00001?.00001:d.y);
    bool wall=t<ty||ty<=0.;
    if(!wall)t=ty;
    // Intersect the colonnade in front of the curved masonry.
    vec2 pillar=vec2(0.);
    float size=0.;
    for(int j=-5;j<=5;j++){
        float phi=float(j)*TAU/16.;
        vec2 axis=4.18*vec2(sin(phi),-cos(phi));
        vec2 delta=o.xz-axis;
        float proj=-dot(delta,d.xz)/a;
        vec2 closest=delta+proj*d.xz;
        for(int k=0;k<3;k++){
            float rad=k==0?.235:k==1?.286:.34;
            float disc=rad*rad-dot(closest,closest);
            if(disc<=0.)continue;
            float reach=sqrt(disc/a),hit=proj-reach;
            if(k>0){
                float ht=k==1?.215:.145;
                if(abs(d.y)<.00001)continue;
                hit=max(hit,((d.y<0.?-1.+ht:1.5-ht)-o.y)/d.y);
            }
            if(hit>0.&&hit<t&&hit<=proj+reach){
                t=hit;
                pillar=axis;
                size=rad;
            }
        }
    }
    vec3 p=o+t*d;
    float px=t/((uCamMode==1?2.62:1.16)*uResolution.y);
    vec2 q=p.xz-center;
    float r=length(q),dist=length(p.xz-pool);
    vec3 cool=vec3(.022,.037,.055),warm=vec3(.16,.078,.03);
    float y=min(p.y+1.,1.5-p.y);
    if(size>0.){
        vec2 n=(p.xz-pillar)/size;
        float g=stone(vec2(atan(n.y,n.x+1.e-7)*size,p.y)+pillar);
        float sky=max(0.,dot(n,normalize(-pillar+vec2(-2.,1.))));
        float bounce=max(0.,dot(n,normalize(pool-pillar)));
        float facing=max(0.,dot(n,-d.xz));
        float edge=groove(y-.245,.012,px)+groove(y-.19,.007,px);
        float shade=.21+.79*smoothstep(0.,.32,y);
        c=(cool*(.13+.97*sky*sky)+warm*(bounce*2.5/(dist*dist)))*shade*
          (.08+1.8*g)*(.64+.36*facing+.48*edge);
        if(dot(n,n)<.998)c*=1.66;
    }else if(wall){
        float u=atan(p.x,p.z)*24./TAU;
        float g=stone(vec2(u,p.y));
        float joint=groove(fract(p.y*2.+.5)-.5,.008,2.*px);
        float seam=groove(fract(u+.5*floor(p.y*2.+.5))-.5,.005,px);
        c=cool*(.24+.28*g)*smoothstep(0.,.64,y)*(1.-.42*max(joint,seam));
    }else if(d.y<0.){
        vec2 uv=mat2(.957,.29,-.29,.957)*p.xz;
        vec2 tile=uv/vec2(1.16,.74);
        tile.x+=.5*mod(floor(tile.y),2.);
        float id=lattice(vec3(floor(tile),0.));
        vec2 e=(.5-abs(fract(tile)-.5))*vec2(1.16,.74);
        float g=stone(uv+id*2.);
        float aa=min(.055,px/abs(d.y));
        float joint=groove(min(e.x,e.y),.005+.004*(1.-g),aa);
        float pits=smoothstep(.61,.82,grain(vec3(uv*142.,1.))+.27*(g-.5));
        float polish=grain(vec3(uv*vec2(24.,110.),3.));
        float reflection=length(q+d.xz*2.5/(-d.y));
        float glint=gaussianProfile(reflection/(.54+.67*g+.26*polish));
        Lamp l=lighting(p);
        float shadow=l.irradiance.r>0.?lightTransmission(p,l):1.;
        vec3 direct=l.irradiance*shadow*l.dir.y*.066;
        c=cool*.83+warm*.93/(1.+dist*dist*3.)+direct;
        c+=vec3(.94,.71,.43)*glint*(.14+polish);
        c*=(.03+1.65*g+.30*id-.21*pits)*(1.-.8*joint)*(.3+.7*smoothstep(0.,.42,5.-length(p.xz)));
    }else{
        float g=stone(q);
        c=(cool*.5+warm*.47/(.35+r*r))*(.26+1.4*g);
        c*=1.-.65*groove(r-.56,.014,px*3.)-.53*groove(r-.76,.009,px*3.);
        c+=warm*2.*groove(r-.53,.009,px*3.);
        float aa=px*.68/d.y;
        if(r<radius+aa){
            vec3 soffit=c;
            vec2 k=d.xz/d.y;
            float h=(-dot(k,q)+sqrt(max(0.,dot(k,q)*dot(k,q)+dot(k,k)*(radius*radius-dot(q,q)))))/max(.0001,dot(k,k));
            vec2 side=(q+h*k)/radius;
            float incidence=max(0.,-dot(side,slope));
            c=vec3(1.,.67,.34)*(.32+incidence*3.)*(.6+g);
            c=mix(c,vec3(4.,3.1,1.9),smoothstep(.075-px,.075+px,h));
            c=mix(c,soffit,smoothstep(radius-aa,radius+aa,r));
        }
    }
    if(size==0.&&!wall){
        float phi=TAU/16.*floor(.5+atan(p.x,-p.z+1.e-8)*16./TAU);
        float gap=length(p.xz-4.18*vec2(sin(phi),-cos(phi)))-.34;
        c*=1.-.91*exp(-max(0.,gap)*8.);
    }
    return t;
}
// Dust on staggered depth planes. One orbit per particle, no cell reseeding.
vec3 dust(vec3 o,vec3 d,float stop){
    float energy=0.;
    for(int j=0;j<30;j++){
        float z=-.98+.081*(float(j)+lattice(vec3(j,1,2)));
        float t=(z-o.z)/d.z;
        if(t>=stop)continue;
        vec3 p=o+t*d;
        if(length(p.xz-center+slope*(1.5-p.y))>.505)continue;
        vec2 coord=p.xy*6.;
        vec3 id=vec3(floor(coord),float(j));
        float seed=lattice(id);
        float theta=angle+TAU*seed;
        vec2 offset=.65*(vec2(lattice(id+1.),lattice(id+2.))-.5)
                     +vec2(.12*cos(theta),.115*sin(theta+z));
        vec2 delta=(fract(coord)-.5-offset)/6.;
        float width=max(.00155,t/((uCamMode==1?3.4:1.45)*uResolution.y));
        float flash=exp(-dot(delta,delta)/(width*width));
        energy+=flash*(.023+.44*seed*seed*seed)*min(1.,.0028/width)*lighting(p).irradiance.x*.058;
    }
    return vec3(1.,.76,.43)*energy;
}
float air(vec3 p,vec3 d,float len){
    int count=uReference!=0?144:40;
    float ds=len/float(count),tau=0.;
    for(int i=0;i<count;i++)tau+=extinction(p+d*((float(i)+.5)*ds))*ds;
    return exp(-tau);
}
void main(){
    angle=TAU*fract(uTime/3.);
    slope=vec2(.49+.285*sin(angle),-.25+.09*cos(angle));
    if(uLightMode==2)slope=vec2(.78+.115*sin(angle),-.08);
    if(uLightMode==3)slope=vec2(.19+.23*sin(angle),-.46+.055*cos(angle));
    pool=center-2.5375*slope;
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 o=vec3(-.24,.29,4.48);
    vec3 target=uCamMode==1?vec3(pool.x,-.57,pool.y):vec3(-.19,.17,0.);
    vec3 f=normalize(target-o),right=normalize(cross(f,vec3(0,1,0)));
    vec3 d=normalize(f*(uCamMode==1?5.25:2.32)+uv.x*right+uv.y*cross(right,f));
    vec3 c;
    float stop=room(o,d,c);
    vec2 span=volumeSpan(o,d);
    float lo=max(span.x,0.),hi=min(span.y,stop);
    // Along a camera ray the projection onto the aperture is affine.
    vec2 b=o.xz-center+slope*(1.5-o.y),m=d.xz-slope*d.y;
    float a=max(dot(m,m),1.e-7),mid=-dot(b,m)/a;
    vec2 off=b+m*mid;
    float halfSpan=sqrt(max(0.,(.51*.51-dot(off,off))/a));
    float start=clamp(mid-halfSpan,lo,hi),end=clamp(mid+halfSpan,lo,hi);
    if(end<=start){start=hi;end=hi;}
    float total=air(o+d*lo,d,hi-lo);
    float T=air(o+d*lo,d,start-lo);
    vec3 sum=ambient*.36*(1.-T);
    if(end>start){
        int count=uReference!=0?144:64;
        float ds=(end-start)/float(count);
        for(int i=0;i<count;i++){
            vec3 p=o+d*(start+(float(i)+.5)*ds);
            Lamp l=lighting(p);
            float tr=segmentTransmission(extinction(p),ds);
            vec3 src=ambient*.36;
            if(l.irradiance.x>0.)src+=l.irradiance*phaseHG(dot(d,l.dir),anisotropy)*lightTransmission(p,l);
            sum+=T*(1.-tr)*src*albedo;
            T*=tr;
            if(T<.02)break;
        }
    }
    float farT=clamp(total/T,0.,1.);
    c=dust(o,d,stop)+sum+T*mix(ambient*.36,c,farT);
    T*=farT;
    // Soft optical spill, evaluated around the projected opening.
    if(d.y>.01){
        vec2 rim=o.xz-center+d.xz*(1.21/d.y);
        c+=vec3(.42,.23,.084)*(gaussianProfile(length(rim)/.65)+.25*gaussianProfile(length(rim)/1.16));
    }
    // ACES fit by Krzysztof Narkowicz
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(uDebug==1?vec3(T):c,1.);
}
